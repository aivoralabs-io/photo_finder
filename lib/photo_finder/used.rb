# frozen_string_literal: true

require 'fileutils'

module PhotoFinder
  # The photos used already, so that no two alike come: in one run, and in a longer memory — of a site, of all the sites of
  # one owner — when a list of them is given. The same one: by its page or address, by its look, or by an author and tags that
  # are nearly the same (one series).
  #
  #   PhotoFinder.find(task, used: ['https://pixabay.com/photos/…'])            # pages, or rows
  #   PhotoFinder.find_all('tasks', out: 'photos', used: PhotoFinder::Used::Log.new('used.jsonl'))
  #
  # The list: anything with each, which gives addresses or rows (page, look, author, about), and <<,
  # when it has one, is given the row of every photo found.
  class Used
    # the share of the words of the shorter that two photos have in common: of one author, of any
    SERIES = 0.6
    SAME = 0.85
    # fewer words say nothing
    FEWEST = 5

    # told: what is said of it; before: it is of the list, not of this run.
    Row = Struct.new(:name, :look, :author, :told, :eye, :before) do
      def words = @words ||= Words.stems(told)
    end

    # A list kept in a file, a line of JSON for each photo; several processes may write into it.
    class Log
      include Enumerable

      def initialize(path) = @path = File.expand_path(path)

      def each
        return unless File.file?(@path)

        File.foreach(@path) { |line| yield JSON.parse(line) unless line.strip.empty? }
      end

      def <<(row)
        FileUtils.mkdir_p(File.dirname(@path))
        File.open(@path, 'a') do |file|
          file.flock(File::LOCK_EX)
          file.write("#{JSON.generate(row)}\n")
        end
        self
      end
    end

    def self.of(list) = list.is_a?(Used) ? list : new(list || [])

    def initialize(list = [])
      @list = list
      @rows = {}
      @lock = Mutex.new
      list.each { |one| add(one.is_a?(Hash) ? one : { 'page' => one }) }
    end

    # Takes the photo, if none like it is taken; look: its print, eye: what the sight made of it, once they are
    # known.
    def take!(photo, look: nil, eye: nil)
      row = Row.new(photo.name, look, photo.author, photo.about, eye)
      @lock.synchronize do
        next false if @rows.any? { |name, other| name == row.name ? (row.look || row.eye).nil? : same?(row, other) }

        @rows[row.name] = row
        true
      end
    end

    # One of a run before, a row.
    def add!(told) = @lock.synchronize { add(told) }

    def free!(name) = @lock.synchronize { @rows.delete(name) }
    def include?(name) = @lock.synchronize { @rows.key?(name) }

    # It was given to the caller: the list is told.
    def keep!(row) = (@lock.synchronize { @list << row } if @list.respond_to?(:<<) && !@list.frozen?)

    # How near its idea is to that of the nearest one used, 0 to 1: the rare words in common weigh more. weights: of the
    # words, see Used.weights.
    def nearness(photo, weights)
      words = Words.stems(photo.about)
      rows = @lock.synchronize { @rows.values.reject(&:before) }
      rows.map do |row|
        if row.words.empty?
          0
        else
          common(words, row.words, weights) + (row.author && row.author == photo.author ? 0.2 : 0)
        end
      end.max || 0
    end

    # What each word of the photos is worth: one that all of them have — nothing.
    def self.weights(photos)
      counts = photos.flat_map { Words.stems(_1.about).to_a }.tally
      counts.transform_values { |count| Math.log((photos.size + 1) / count.to_f) }
    end

    private

    def add(told)
      name = told['page'] || told['url'] || told['path'] || (told['id'] && "#{told['source']}:#{told['id']}")
      return unless name

      look = told['look']&.to_i(16)
      @rows[name] = Row.new(name, look, told['author'], told['about'], nil, true)
    end

    def same?(one, other)
      return true if Look.alike?(one.look, other.look)
      return true if one.eye && other.eye && Sight.alike?(one.eye, other.eye)

      series = one.author && one.author == other.author
      return false if other.before && !series # there may be thousands of them
      return false if [one.words.size, other.words.size].min < FEWEST

      share = (one.words & other.words).size / (one.words | other.words).size.to_f
      share >= (series ? SERIES : SAME)
    end

    def common(one, other, weights)
      worth = ->(words) { words.sum { weights.fetch(_1, 1) } }
      least = [worth.call(one), worth.call(other)].min
      least.positive? ? worth.call(one & other) / least : 0
    end
  end
end
