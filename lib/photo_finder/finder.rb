# frozen_string_literal: true

module PhotoFinder
  # A task in, a picture out, always: the spares of a search before, the library of the application, the banks for each of the
  # words in their order, and last — a gradient. A bank without a key or room, resting or down is passed by; a photo is
  # judged by what the bank says of it, its file is checked, and when it is no good the next candidate is taken.
  class Finder
    SPARES = 5
    # a file is of the size told, or nearly
    TOLD = 0.9
    # photos so near to the best one are as good, and any of them may be taken
    AS_GOOD = 0.05

    # used: the photos no photo of the task may be like, see Used.
    def initialize(task, used: Used.new)
      @task = task
      @used = Used.of(used)
      @faded = Set.new
      @eyes = PhotoFinder.config.eyes
      @seen = {}
      @unsure = []
      @small = {}
      @avoid = task.avoid.to_set
      @hosts = Hosts.new
    end

    # patience: seconds the caller is ready to wait for the limits of the banks; when only they are in the way of a good photo,
    # and there will be room by then, nil is given back, and wait says in how many seconds to call again.
    def call(spares: [], patience: 0)
      searches(spares, patience) do |photos, all, last|
        result = first_good(last ? photos : picked(photos, all), all, last: last)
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
        photos = all.reject { avoided?(_1) || @used.include?(_1.name) }
        return picked(photos, all).first(count) if photos.any?
      end
      raise Busy.new(@wrong.uniq.join('; '), wait: wait) if @later

      []
    end

    private

    # What to try, list by list: the spares, the library, for each of the words what is good at the banks, asked one after
    # another till one has it; at the end those that will do, of all the words, the best first, after them those the sight is
    # not sure of, and old pictures.
    # The second list is all that there is so far, for the spares.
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
          good = found.select { _1.score >= Words::GOOD && !aged?(_1) }
          yield good, found if good.any?
        end
        found
      end
      return if worth?(patience)

      weak = ordered(weak.uniq(&:name))
      yield weak.reject { aged?(_1) }, weak
      unsure = @unsure.sort_by.with_index { |photo, i| [-photo.sight.to_f, i] }
      old = ordered(weak.select { aged?(_1) && _1.score >= Words::LEAST })
      yield [*unsure, *old].uniq(&:name), weak, true
    end

    def ordered(photos) = photos.sort_by.with_index { |photo, i| [-photo.score, i] }

    # Those as good as the best one are taken not in the order of the bank, which all who ask get, but by the ident of the
    # task: always the same for it, another for another one. Whose idea is far from that of the photos used goes first.
    def picked(photos, all)
      best = photos.first&.score or return photos
      equal, others = photos.partition { _1.score >= [best - AS_GOOD, Words::GOOD].max }
      return photos if equal.size < 2

      weights = Used.weights(all)
      equal.sort_by do |photo|
        [@used.nearness(photo, weights).round(1), Digest::SHA256.hexdigest("#{@task.ident} #{photo.name}")]
      end + others
    end

    # An old picture, or one without colour, when the task does not ask for such.
    def aged?(photo) = @faded.include?(photo.name) || (!old_too? && Words.aged?(photo.about, photo.year, Words.list(@task.see)))

    # Whether an old picture is as good as any.
    def old_too? = @old_too ||= Words.asks_old?([@task.see, *@task.context].join(' '), @task.kind)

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

    def score(photo, words)
      sure = Words.score(photo.about, words, context: @task.context, colours: @task.named_colours, kind: @task.kind,
                                             year: photo.year, old: old_too? || Words.asks_old?(words))
      @faded.include?(photo.name) ? [sure - Words::AGED, 0].max.round(2) : sure
    end

    def unwanted = @task.unwanted + PhotoFinder.config.exclude

    def fits?(photo)
      photo.width.to_i >= @task.min_width && photo.height.to_i >= @task.min_height && @task.shaped?(photo.width, photo.height) &&
        (photo.quiet? || (@task.credit? && photo.captioned?)) && !avoided?(photo) && !Words.names?(photo.about, unwanted)
    end

    def avoided?(photo) = [photo.page, photo.url, photo.path].compact.any? { @avoid.include?(_1) }

    # The first whose file is good; the others of all are its spares.
    def first_good(photos, all, last: false)
      photos.each do |photo|
        next if avoided?(photo) || @failed.include?(photo.name) || (put_off?(photo) && !last) || !@used.take!(photo)

        begin
          next unless seen?(photo, small(photo), last)

          body = photo.path ? File.binread(photo.path) : @hosts.download(photo.url)
          picture = checked(body)
          next unless small(photo) || seen?(photo, body, last)
        rescue Error, SystemCallError => e
          refuse!(photo, e)
          next
        end
        spares = all.reject { @used.include?(_1.name) || @failed.include?(_1.name) || avoided?(_1) }.first(SPARES)
        about = { **told(photo), 'spares' => spares.map(&:row) }
        @used.keep!(about.slice('page', 'url', 'path', 'author', 'about', 'look').compact)
        return result(body, picture, about)
      end
      nil
    end

    # It was looked at already and is left for the end.
    def put_off?(photo) = @faded.include?(photo.name) || @seen.key?(photo.name)

    def refuse!(photo, error)
      @used.free!(photo.name)
      @failed << photo.name
      busy!(error) if error.is_a?(Busy)
      @wrong << "#{photo.name}: #{error.is_a?(Error) ? error.message : error.class}"
    end

    # The small copy the bank has, to look at before the file; nil — there is none, or it does not come.
    def small(photo)
      @small.fetch(photo.name) do
        @small[photo.name] = (@hosts.download(photo.thumb) if photo.thumb)
      rescue Error
        @small[photo.name] = nil
      end
    end

    # Whether it looks like none of those used and, till the last, is not black and white.
    def seen?(photo, bytes, last)
      return true unless bytes

      look = Look.new(bytes)
      photo.look = look.print
      if !last && !old_too? && look.grey?
        @faded << photo.name
        photo.score = [photo.score.to_f - Words::AGED, 0].max.round(2)
        @used.free!(photo.name)
        return false
      end
      return false unless shows?(photo, bytes, last)
      return true if (photo.look || @seen[photo.name]).nil? || @used.take!(photo, look: photo.look, eye: @seen[photo.name])

      raise Error, 'looks like one used already'
    end

    # Whether the sight, when it is on, sees there what is asked. What it is not sure of waits for the end.
    def shows?(photo, bytes, last)
      return true if @eyes.nil? || last

      photo.sight = sight(photo, bytes) if @seen.size < PhotoFinder.config.glances
      return true if photo.sure

      @unsure << photo
      @used.free!(photo.name)
      false
    end

    # How near the picture is to the words of the task, the thing or a neighbour; nil — it cannot be looked at.
    def sight(photo, bytes)
      vector = @seen[photo.name] = @eyes.picture(bytes) or return
      near = nearest(vector, @task.phrases)
      other = nearest(vector, [*@task.unwanted, *(Sight::DRAWN unless old_too?)])
      raise Error, 'the sight sees something else' if near < Sight::OTHER || near < other

      photo.sure = near >= Sight::SHOWS
      near.round(3)
    rescue Error
      raise
    rescue StandardError => e
      PhotoFinder.log(:warn, "the sight: #{e.class}")
      @seen[photo.name] = nil
    end

    def nearest(vector, texts) = texts.map { Sight.near(vector, @eyes.words(_1)) }.max || -1

    def told(photo)
      { 'bank' => photo.bank, 'page' => photo.page, 'url' => photo.url, 'path' => photo.path, 'author' => photo.author,
        'licence' => photo.licence, 'credit' => photo.credit, 'about' => photo.about.to_s[0, 300], 'score' => photo.score,
        'sure' => photo.sure || false, 'sight' => photo.sight, 'look' => photo.look&.to_s(16) }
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
