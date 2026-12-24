# frozen_string_literal: true

module PhotoFinder
  # A task in, a picture out, always: the spares of a search before, the library of the application, the banks for each of the
  # words in their order, and last — a gradient. A bank without a key or room, resting or down is passed by; a photo is
  # judged by what the bank says of it, its file is checked, and when it is no good the next candidate is taken.
  class Finder
    SPARES = 5
    # a file is of the size told, or nearly
    TOLD = 0.9

    def initialize(task, taken: Taken.new)
      @task = task
      @taken = taken
      @avoid = task.avoid.to_set
      @hosts = Hosts.new
    end

    # patience: seconds the caller is ready to wait for the limits of the banks; when only they are in the way of a good photo,
    # and there will be room by then, nil is given back, and wait says in how many seconds to call again.
    def call(spares: [], patience: 0)
      searches(spares, patience) do |photos, all|
        result = first_good(photos, all)
        return result if result
      end
      gradient unless worth?(patience)
    end

    # Seconds till a bank passed by for its limit has room; nil — there was none such.
    def wait = @waits.min

    # The photos find would try, in the same order, without a file of any: those of the first words that have good ones. When
    # there are none because the banks did not answer — Busy.
    def candidates(count)
      searches([], 0) do |_, all|
        photos = all.reject { avoided?(_1) || @taken.include?(_1.name) }
        return photos.first(count) if photos.any?
      end
      raise Busy.new(@wrong.uniq.join('; '), wait: wait) if @later

      []
    end

    private

    # What to try, list by list: the spares, the library, for each of the words what is good at the banks, asked one after
    # another till one has it; at the end those that will do, of all the words, the best first. The second list is all that
    # there is so far, for the spares.
    def searches(spares, patience)
      @wrong = []
      @later = false
      @waits = []
      @failed = Set.new
      [spares.map { Photo.of(_1) }, library].each { |photos| yield photos, photos }
      weak = @task.phrases.flat_map do |words|
        found = []
        answers(words) do |photos|
          found = judged(found + photos) { score(_1, words) }
          good = found.take_while { _1.score >= Words::GOOD }
          yield good, found if good.any?
        end
        found
      end
      return if worth?(patience)

      weak = weak.uniq(&:name).sort_by.with_index { |photo, i| [-photo.score, i] }
      yield weak, weak
    end

    def worth?(patience) = !wait.nil? && wait <= patience

    def library
      rows = Array(PhotoFinder.config.library&.call(@task)).map { Photo.of(_1) }
      rows = rows.reject { |photo| Words.names?(photo.about, unwanted) }
      judged(rows) { |photo| @task.phrases.map { |words| score(photo, words) }.max }
    rescue StandardError => e
      PhotoFinder.log(:warn, "the library: #{e.class}")
      []
    end

    # The photos of each bank asked that fit the task.
    def answers(words)
      if Banks.groups(words, kind: @task.kind).empty?
        @later = true
        @wrong << 'no bank is on'
      end
      Banks.each_answer(words, @task) do |photos, error|
        if error
          busy!(error) if error.is_a?(Busy)
          @wrong << error.message
        else
          yield photos.select { fits?(_1) }
        end
      end
    end

    def busy!(error)
      @later = true
      @waits << error.wait if error.wait
    end

    def judged(photos)
      photos.each { _1.score = yield _1 }
      photos.select { _1.score >= Words::LEAST }.sort_by.with_index { |photo, i| [-photo.score, i] }
    end

    def score(photo, words) = Words.score(photo.about, words, context: @task.context, colours: @task.named_colours)

    def unwanted = @task.unwanted + PhotoFinder.config.exclude

    def fits?(photo)
      photo.width.to_i >= @task.min_width && photo.height.to_i >= @task.min_height && @task.shaped?(photo.width, photo.height) &&
        (photo.quiet? || (@task.credit? && photo.captioned?)) && !avoided?(photo) && !Words.names?(photo.about, unwanted)
    end

    def avoided?(photo) = [photo.page, photo.url, photo.path].compact.any? { @avoid.include?(_1) }

    # The first whose file is good; the others of all are its spares.
    def first_good(photos, all)
      photos.each do |photo|
        next if avoided?(photo) || @failed.include?(photo.name) || !@taken.take!(photo.name)

        begin
          body = photo.path ? File.binread(photo.path) : @hosts.download(photo.url)
          picture = checked(body)
        rescue Error, SystemCallError => e
          @taken.free!(photo.name)
          @failed << photo.name
          busy!(e) if e.is_a?(Busy)
          @wrong << "#{photo.name}: #{e.is_a?(Error) ? e.message : e.class}"
          next
        end
        spares = all.reject { @taken.include?(_1.name) || @failed.include?(_1.name) || avoided?(_1) }.first(SPARES)
        return result(body, picture, { **told(photo), 'spares' => spares.map(&:row) })
      end
      nil
    end

    def told(photo)
      { 'bank' => photo.bank, 'page' => photo.page, 'url' => photo.url, 'path' => photo.path, 'author' => photo.author,
        'licence' => photo.licence, 'credit' => photo.credit, 'about' => photo.about.to_s[0, 300], 'score' => photo.score }
    end

    def checked(body)
      picture = Picture.read(body)
      raise Error, 'not a picture' unless picture
      raise Error, 'a broken file' unless picture.whole?
      if picture.width < @task.min_width * TOLD || picture.height < @task.min_height * TOLD
        raise Error, "a file of #{picture.width}x#{picture.height}, too small"
      end
      raise Error, "a file of #{picture.width}x#{picture.height}, of another shape" unless @task.shaped?(picture.width,
                                                                                                         picture.height)
      raise Error, 'refused by the check' if PhotoFinder.config.check && !PhotoFinder.config.check.call(body, picture.extension)

      picture
    end

    def gradient
      width, height = @task.drawn
      body = Gradient.draw(@task.ident, width: width, height: height, colours: @task.colours)
      reason = @wrong.uniq.first(5).join('; ')
      reason = "no room at the banks in the time given: #{reason}" if wait
      reason = "nothing shows it: #{@task.phrases.join('; ')}" if reason.empty?
      result(body, Picture.read(body),
             { 'placeholder' => true, 'reason' => reason, 'later' => @later || nil, 'wait' => wait })
    end

    def result(body, picture, about)
      told = { 'words' => @task.see, 'width' => picture.width, 'height' => picture.height, 'bytes' => body.bytesize,
               'task' => @task.to_h }.merge(about)
      Result.new(ident: @task.ident, body: body, extension: picture.extension, about: told.reject do |_, value|
        value.nil? || value == []
      end)
    end

    # The files of a host one after another with a pause between them; one too many (429, 503) is asked again after a while, a
    # host that stays busy is left to rest.
    class Hosts
      TOO_MANY = [429, 503].freeze
      TURNS = Mutex.new

      class << self
        # Each download takes its turn at the host, those of other threads too.
        def turn(host)
          now = PhotoFinder.now
          turn = TURNS.synchronize do
            @asked ||= {}
            @asked[host] = [now, @asked[host] && (@asked[host] + PhotoFinder.config.pause)].compact.max
          end
          sleep(turn - now) if turn > now
        end
      end

      def download(url)
        host = Http.parse(url).hostname
        name = "host:#{host}"
        rest = Rests.rest(name)
        raise Busy.new("#{host}: rests", wait: rest['till'] - Time.now.to_i) if rest

        response = patiently(host, name) do
          Http.follow(url, headers: { 'Accept' => 'image/*' }, max_bytes: PhotoFinder.config.max_bytes,
                           within: PhotoFinder.config.download_timeout)
        end
        raise Error, "#{host}: #{response.status}" unless response.success?
        raise Error, "#{host}: the file is too large" if response.truncated

        response.body
      rescue *Http::FAILURES => e
        raise Busy, "#{host}: #{e.class}"
      end

      private

      def patiently(host, name)
        waits = PhotoFinder.config.repeats.dup
        loop do
          Hosts.turn(host)
          response = yield
          return response unless TOO_MANY.include?(response.status)

          wait = waits.shift
          if wait.nil? || response.retry_after > wait
            seconds = [response.retry_after, Rests::SLOW].max
            Rests.rest!(name, seconds, response.status)
            raise Busy.new("#{host}: #{response.status}, too many requests", wait: seconds)
          end
          sleep(wait)
        end
      end
    end
  end
end
