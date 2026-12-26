# frozen_string_literal: true

module PhotoFinder
  # Tries a source of your own the way a search uses it, and tells what is wrong in it. It takes no photo, unless hooks: true.
  #
  #   told = PhotoFinder.check_source(MySource.new, see: 'cup')
  #   told[:faults] # => ["photo 3: no licence"], empty when all is well
  #   told[:photos] # the photos as the search reads them
  class SourceCheck
    KEY = :checked_source
    # so many photos have their files read
    FILES = 3

    def initialize(source, task, hooks: false)
      @source = Sources.made(source)
      @task = Task.new({ 'ident' => 'check', 'see' => 'cup' }.merge(task.transform_keys(&:to_s)))
      @hooks = hooks
      @faults = []
      @photos = []
    end

    def call
      if @source.respond_to?(:search)
        ready && search
      else
        @faults << 'it has no search(ask)'
      end
      { faults: @faults, photos: @photos }
    end

    private

    def ready
      return true if !@source.respond_to?(:ready?) || @source.ready?

      @faults << 'ready? is false: it would not be asked'
      false
    rescue StandardError, NotImplementedError => e
      fault('ready?', e)
    end

    def search
      entry = Sources::Entry.new(KEY, @source)
      began = PhotoFinder.now
      list = @source.search(entry.ask(@task.see, @task))
      late(began, entry)
      return @faults << "search gave #{list.class}, not an Array" unless list.is_a?(Array)

      list.each.with_index(1) { |row, i| read(entry, row, i) }
      @faults << "search found nothing for \"#{@task.see}\": give the check a task it has photos for" if list.empty?
      @photos.first(FILES).each.with_index(1) { |photo, i| files(entry, photo, i) }
      hooks if @hooks && @photos.any?
    rescue StandardError, NotImplementedError => e
      fault('search', e)
    end

    def late(began, entry)
      took = PhotoFinder.now - began
      @faults << "search took #{took.round(1)} s of the #{entry.seconds} it is given" if took > entry.seconds
    end

    def read(entry, row, number)
      return @faults << "photo #{number}: #{row.class}, not a Hash" unless row.respond_to?(:to_h)

      unknown = row.to_h.keys.map(&:to_s) - Source::FIELDS - Photo.members.map(&:to_s)
      @faults << "photo #{number}: unknown #{unknown.join(', ')}" if unknown.any?
      photo = entry.made([row]).first or return @faults << "photo #{number}: a field of it cannot be read"
      @faults.concat(wrong(photo).map { "photo #{number}: #{_1}" })
      @photos << photo
    end

    def wrong(photo)
      [('no licence' if photo.licence.to_s.empty?),
       ('nothing in about or tags' if photo.about.to_s.strip.empty?),
       ('no page, url, path or id' if photo.name.nil?),
       ('no url, path or file(photo)' if [photo.url, photo.path].compact.empty? && !@source.respond_to?(:file)),
       ("no such file: #{File.basename(photo.path)}" if photo.path && !File.file?(photo.path)),
       ('its licence asks for a credit, and there is none' unless photo.quiet? || photo.captioned?)].compact
    end

    # What file and small give; a photo by its address is not loaded.
    def files(entry, photo, number)
      { file: entry.file(photo), small: entry.small(photo) }.each do |name, body|
        next if body.nil?

        picture = Picture.read(body) or next @faults << "photo #{number}: #{name} gave no picture"
        next if name == :small || photo.width.nil? || [picture.width, picture.height] == [photo.width, photo.height]

        @faults << "photo #{number}: told #{photo.width}x#{photo.height}, the file is #{picture.width}x#{picture.height}"
      end
    rescue Error => e
      @faults << "photo #{number}: #{e.message}"
    end

    def hooks
      photo = @photos.first
      @source.taken(photo.dup, @task) if @source.respond_to?(:taken)
      @source.released(photo.dup, @task) if @source.respond_to?(:released)
      @source.refused(photo.dup, @task, 'a check') if @source.respond_to?(:refused)
      @faults << 'banned gave no Array' if @source.respond_to?(:banned) && !@source.banned.is_a?(Array)
    end

    # Its author runs it: the whole text is told.
    def fault(name, error)
      @faults << "#{name}: #{error.class}: #{error.message}"
      false
    end
  end
end
