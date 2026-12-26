# frozen_string_literal: true

module PhotoFinder
  # A task in, a picture out, always: the spares of a search before, the library of the application, the banks for each of the
  # words in their order, and last — a gradient. A bank without a key or room, resting or down is passed by; a photo is
  # judged by what the bank says of it, its file is checked, and when it is no good the next candidate is taken.
  class Finder
    include Looking
    include AtHome

    SPARES = 5
    # what is counted by its own words, the rest is a file that is no good
    COUNTED = ['nobody is seen on it', 'not looked at', 'looks like one used already', 'refused by the check', 'banned',
               Sources::Entry::NOT_GIVEN].freeze
    # what the source of a photo is not told: it said so itself, or the photo may come yet
    UNTOLD = [NOWHERE, Sources::Entry::NOT_GIVEN, 'banned', 'not looked at'].freeze
    # a file is of the size told, or nearly
    TOLD = 0.9
    # photos so near to the best one are as good, and any of them may be taken
    AS_GOOD = 0.05

    # used: the photos no photo of the task may be like, see Used.
    def initialize(task, used: Used.new)
      @task = task
      @country = task.country
      @used = Used.of(used)
      @faded = Set.new
      @eyes = PhotoFinder.config.eyes
      @judge = Judge.new(@eyes, task, old: old_too?) if @eyes
      @vectors = {}
      @verdicts = {}
      @looked = []
      @small = {}
      @late = 0
      @counts = Hash.new { |all, why| all[why] = Set.new }
      @avoid = task.avoid.to_set
      @hosts = Hosts.new
    end

    # patience: seconds the caller is ready to wait for the limits of the banks; when only they are in the way of a good photo,
    # and there will be room by then, nil is given back, and wait says in how many seconds to call again.
    def call(spares: [], patience: 0)
      searches(spares, patience) do |photos, all, last|
        result = vouched(photos, all) || chosen(photos, all, last)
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

    # The bytes of the small copy of a photo; nil — it has none.
    def self.small(photo)
      small = PhotoFinder.config.sources[photo.source]&.small(photo)
      return small if small
      return Hosts.new.download(photo.thumb, small: true) if photo.thumb

      File.binread(photo.path) if photo.path
    end

    private

    def chosen(photos, all, last)
      return first_good(photos, all, last: true) if last

      @eyes ? by_sight(photos, all) : first_good(picked(photos, all), all)
    end

    # What to try, list by list: the spares, the library, for each of the words what is good at the banks, asked one after
    # another till one has it, first with the name of the country, when the task has one; at the end those that will do, of all
    # the words, the best first, or, with the sight, those it is not sure of; and old pictures.
    # The second list is all that there is so far, for the spares.
    def searches(spares, patience, &)
      @wrong = []
      @later = false
      @waits = []
      @failed = Set.new
      weak = at_home(spares.map { Photo.of(_1) }.reject { abroad?(_1) }, &)
      return if worth?(patience)

      weak += asked(&)
      return if worth?(patience)

      weak = ordered(weak.uniq(&:name))
      unsure = @eyes ? doubtful(weak) : []
      yield weak.reject { aged?(_1) }, weak unless @eyes
      old = ordered(weak.select { aged?(_1) && _1.score >= Words::LEAST })
      yield unsure, weak, true if @eyes
      yield old, weak, true
    end

    # For each of the words what the banks have; the block is given what is good and all there is. The photos found, all.
    # country: only those whose source names it, asked with its name.
    def asked(country = nil)
      enough = PhotoFinder.config.sources.enough
      one = enough < 2
      @task.phrases.each_with_index.flat_map do |words, i|
        @asking = i
        found = []
        good = []
        shown = true
        answers(words, country) do |photos|
          photos = photos.select { here?(_1) } if country
          found = judged(found + photos) { score(_1, words) }
          good = found.select { _1.score >= Words::GOOD && !aged?(_1) }
          shown = good.size >= [enough, 1].max
          yield good, found if shown || (one && @eyes && found.any?)
        end
        # fewer than wanted, and nobody else to ask
        yield good, found if !one && !shown && found.any? && (good.any? || @eyes)
        found
      end
    end

    def ordered(photos) = photos.sort_by.with_index { |photo, i| [-photo.score, i] }

    # Those as good as the best one are taken not in the order of the bank, which all who ask get, but by the ident of the
    # task: always the same for it, another for another one. Whose idea is far from that of the photos used goes first.
    def picked(photos, all)
      best = photos.first&.score or return photos
      equal, others = photos.partition { _1.score >= [best - AS_GOOD, Words::GOOD].max }
      return photos if equal.size < 2

      by_ident(equal, all) + others
    end

    def by_ident(photos, all)
      return photos if photos.size < 2

      weights = Used.weights(all)
      photos.sort_by do |photo|
        [@used.nearness(photo, weights).round(1), Digest::SHA256.hexdigest("#{@task.ident} #{photo.name}")]
      end
    end

    # An old picture, or one without colour, when the task does not ask for such.
    def aged?(photo) = @faded.include?(photo.name) || (!old_too? && Words.aged?(photo.about, photo.year, Words.list(@task.see)))

    # Whether an old picture is as good as any.
    def old_too? = @old_too ||= Words.asks_old?([@task.see, *@task.context].join(' '), @task.kind)

    def worth?(patience) = !wait.nil? && wait <= patience

    def library
      rows = Array(PhotoFinder.config.library&.call(@task)).map { Photo.of(_1) }
      rows = rows.reject { |photo| refused?(photo) }
      judged(rows) { |photo| @task.phrases.map { |words| score(photo, words) }.max }
    rescue StandardError => e
      PhotoFinder.log(:warn, "the library: #{e.class}")
      []
    end

    # The photos of each bank asked that fit the task.
    def answers(words, country)
      if Banks.groups([words, country].compact.join(' '), kind: @task.kind).empty?
        @later = true
        @wrong << 'no bank is on'
      end
      Banks.each_answer(words, @task, country) do |photos, error|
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

    def unwanted = @unwanted ||= @task.unwanted + @task.not_said + PhotoFinder.config.exclude

    # By the words of its source alone.
    def refused?(photo)
      return count!('a word that is not wanted', photo) if Words.names?(photo.about, unwanted)
      return true if abroad?(photo)
      return count!('its source says who is on it', photo) if [photo.person, @task.person].compact.uniq.size > 1
      return false if @eyes || @task.must_show.nil? || photo.person || Words.somebody?(photo.about)

      count!('nobody is named', photo)
    end

    def fits?(photo)
      sized = photo.width.to_i >= @task.min_width && photo.height.to_i >= @task.min_height &&
              @task.shaped?(photo.width, photo.height)
      free = photo.quiet? || (@task.credit? && photo.captioned?)
      return sized && free && !avoided?(photo) && !refused?(photo) unless photo.source

      # the author of a source is told why
      return !count!('of another size or shape', photo) unless sized
      return !count!('its licence does not let it', photo) unless free

      !avoided?(photo) && !refused?(photo)
    end

    def avoided?(photo)
      [photo.page, photo.url, photo.path, photo.name].compact.any? { @avoid.include?(_1) } ||
        (banned?(photo) && count!('banned', photo))
    end

    # Whether a source of the application has forbidden it, wherever it is from.
    def banned?(photo)
      [photo.page, photo.url, photo.path].compact.any? { banned[:names].include?(_1) } || banned_look?(photo.look)
    end

    def banned_look?(look) = !look.nil? && banned[:looks].any? { Look.alike?(look, _1) }
    def banned = @banned ||= PhotoFinder.config.sources.banned

    # The first whose file is good; the others of all are its spares.
    def first_good(photos, all, last: false)
      photos.each do |photo|
        next if avoided?(photo) || @failed.include?(photo.name) || (@faded.include?(photo.name) && !last) || !@used.take!(photo)

        begin
          next unless seen?(photo, small(photo), last)

          proven!(photo, small(photo))

          body = whole(photo)
          picture = checked(body)
          next unless small(photo) || seen?(photo, body, last)

          proven!(photo, body)
          source(photo)&.take!(photo, @task)
        rescue Error, SystemCallError => e
          refuse!(photo, e)
          next
        end
        spares = all.reject { @used.include?(_1.name) || @failed.include?(_1.name) || avoided?(_1) }.first(SPARES)
        about = { **told(photo), 'spares' => spares.map(&:row) }
        @used.keep!(about.slice('page', 'url', 'path', 'source', 'id', 'author', 'about', 'look').compact)
        return result(body, picture, about)
      end
      nil
    end

    def refuse!(photo, error)
      @used.free!(photo.name)
      @failed << photo.name
      busy!(error) if error.is_a?(Busy) && source(photo).nil?
      message = error.is_a?(Error) ? error.message : error.class.to_s
      count!(COUNTED.find { message.start_with?(_1) } || 'no good file', photo)
      @wrong << "#{photo.name}: #{message}"
    end

    # Why photos were passed by, each photo once for a reason; for about. The source of the photo is told too.
    def count!(why, photo)
      new = @counts[why].add?(photo.name)
      source(photo)&.refused(photo, @task, why) if new && !UNTOLD.include?(why)
      true
    end

    def source(photo) = PhotoFinder.config.sources[photo.source]

    # The file: from its source, of the library, or by its address.
    def whole(photo)
      body = source(photo)&.file(photo)
      return body if body
      return File.binread(photo.path) if photo.path
      raise Error, "#{photo.source}: no way to its file" if photo.source && photo.url.nil?

      @hosts.download(photo.url)
    end

    # The small copy the bank has, to look at before the file; nil — there is none, or it does not come.
    def small(photo)
      @small.fetch(photo.name) do
        @small[photo.name] = source(photo)&.small(photo) || (@hosts.download(photo.thumb, small: true) if photo.thumb)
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
      raise Error, 'banned' if banned_look?(photo.look)
      return true if (photo.look || @vectors[photo.name]).nil? || @used.take!(photo, look: photo.look, eye: @vectors[photo.name])

      raise Error, 'looks like one used already'
    end

    def told(photo)
      { 'bank' => photo.bank, 'page' => photo.page, 'url' => photo.url, 'path' => photo.path, 'author' => photo.author,
        'licence' => photo.licence, 'credit' => photo.credit, 'about' => photo.about.to_s[0, 300], 'score' => photo.score,
        'sure' => (photo.sure && settled?(photo)) || false, 'doubt' => doubt(photo), 'sight' => photo.sight,
        'place' => photo.place, 'country' => (@country if here?(photo)),
        'country_by' => (countries(photo)[@country] if here?(photo)), 'source' => photo.source, 'id' => photo.id,
        'checked' => photo.checked || nil, 'look' => photo.look&.to_s(16) }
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

      asked!(body, picture.extension)
      picture
    end

    # The check of the application: false or the reason in words — no.
    def asked!(body, extension)
      check = PhotoFinder.config.check or return
      takes = (check.respond_to?(:parameters) ? check : check.method(:call)).parameters.map(&:first)
      three = takes.include?(:rest) || (takes.count(:req) + takes.count(:opt)) > 2
      answer = check.call(body, extension, *(@task if three))
      return if answer && !answer.is_a?(String)

      raise Error, answer.to_s.empty? ? 'refused by the check' : "refused by the check: #{answer}"
    end

    def gradient
      width, height = @task.drawn
      body = Gradient.draw(@task.ident, width: width, height: height, colours: @task.colours)
      reason = [*elsewhere, *@wrong.uniq.first(5)].join('; ')
      reason = "no room at the banks in the time given: #{reason}" if wait
      reason = "nothing shows it: #{@task.phrases.join('; ')}" if reason.empty?
      result(body, Picture.read(body),
             { 'placeholder' => true, 'reason' => reason, 'later' => @later || nil, 'wait' => wait })
    end

    def result(body, picture, about)
      told = { 'words' => @task.see, 'width' => picture.width, 'height' => picture.height, 'bytes' => body.bytesize,
               'counts' => (@counts.transform_values(&:size) if @counts.any?), 'task' => @task.to_h }.merge(about)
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
        def turn(host, pause = PhotoFinder.config.pause)
          now = PhotoFinder.now
          turn = TURNS.synchronize do
            @asked ||= {}
            @asked[host] = [now, @asked[host] && (@asked[host] + pause)].compact.max
          end
          sleep(turn - now) if turn > now
        end
      end

      # small: the copies a page of the bank shows by the dozen; they need less of a pause.
      def download(url, small: false)
        host = Http.parse(url).hostname
        name = "host:#{host}"
        rest = Rests.rest(name)
        raise Busy.new("#{host}: rests", wait: rest['till'] - Time.now.to_i) if rest

        response = patiently(host, name, PhotoFinder.config.pause / (small ? 4.0 : 1)) do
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

      def patiently(host, name, pause)
        waits = PhotoFinder.config.repeats.dup
        loop do
          Hosts.turn(host, pause)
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
