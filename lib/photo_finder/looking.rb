# frozen_string_literal: true

module PhotoFinder
  # The part of Finder that chooses by the pictures themselves, when the sight is on: the small copies of the candidates are
  # looked at, the likeliest by their words first, till some surely show the thing; of the nearest ones one is taken. What shows
  # only a neighbour waits till the words of the neighbours were asked, what is doubtful — till the very end.
  module Looking
    # looked at together; the next ones only when none of these is sure
    AT_ONCE = 3
    THREADS = 3
    # among the doubtful the words of the bank count too
    WORDS = 0.3
    # photos so near to the best one are as good
    AS_NEAR = 0.015

    private

    # Those a person looked at, when their words fit: the model is not asked.
    def vouched(photos, all)
      good = photos.select { _1.checked && _1.score.to_f >= Words::GOOD && !@verdicts.key?(_1.name) }
      return if good.empty?

      good.each do |photo|
        thing = score(photo, @task.see) >= Words::GOOD
        photo.sure = thing
        photo.doubt = thing ? nil : 'a neighbour'
      end
      first_good(picked(good, all), all)
    end

    # photos: the good ones by their words; all: all there are so far.
    def by_sight(photos, all)
      rest = ordered((all - photos).reject { aged?(_1) })
      look_at(picked(photos.reject { aged?(_1) }, all) + rest)
      kinds = @asking&.zero? && @task.neighbours.any? ? [:shows] : %i[shows neighbour]
      kinds.each do |kind|
        result = first_good(nearest(kind, all), all)
        return result if result
      end
      nil
    end

    def look_at(photos)
      photos = photos.reject { @verdicts.key?(_1.name) || @failed.include?(_1.name) || avoided?(_1) || @used.include?(_1.name) }
      # no more than half of them for one search: the words of the neighbours need theirs; nor for all the searches with the name
      # of the country
      most = PhotoFinder.config.glances
      half = (most / 2.0).ceil
      photos.first([(@at_home ? half : most) - @verdicts.size, half].min.clamp(0..)).each_slice(AT_ONCE) do |some|
        glances(some).each { |photo, vector| judge(photo, vector) }
        break if @verdicts.any? { |_, verdict| verdict.kind == :shows }
      end
    end

    def judge(photo, vector)
      @vectors[photo.name] = vector
      verdict = vector ? @judge.call(vector) : Judge::Verdict.new(kind: :doubtful, why: 'the picture could not be looked at')
      @verdicts[photo.name] = verdict
      photo.sight = verdict.near
      photo.sure = verdict.kind == :shows
      photo.doubt = verdict.why
      @looked << photo
    rescue Error => e
      @failed << photo.name
      count!(e.message, photo)
      @wrong << "#{photo.name}: #{e.message}"
    rescue StandardError => e
      blind(photo, e)
    end

    def blind(photo, error)
      PhotoFinder.log(:warn, "the sight: #{error.class}")
      @verdicts[photo.name] = Judge::Verdict.new(kind: :doubtful, why: 'the sight failed')
      photo.doubt = 'the sight failed'
    end

    # Those of the country first.
    def nearest(kind, all)
      photos = @looked.select { @verdicts[_1.name].kind == kind && !@failed.include?(_1.name) && !@faded.include?(_1.name) }
      photos.partition { here?(_1) }.flat_map { near_first(_1, all) }
    end

    # Of those as near as the best one the choice goes by the ident, as with the words.
    def near_first(photos, all)
      best = photos.map(&:sight).max or return []
      near, others = photos.partition { _1.sight >= best - AS_NEAR }
      by_ident(near, all) + others.sort_by { -_1.sight }
    end

    # The rest for the end: neighbours, then what is nearest, then what was not looked at, then what seems to show what must not
    # be there.
    def doubtful(photos)
      photos = (@looked + photos).uniq(&:name).reject { @failed.include?(_1.name) || aged?(_1) }
      photos.sort_by.with_index do |photo, i|
        kind = @verdicts[photo.name]&.kind
        [kind == :strange ? 1 : 0, kind == :neighbour ? 0 : 1, here?(photo) ? 0 : 1, photo.sight ? 0 : 1,
         -(photo.sight.to_f + (WORDS * photo.score.to_f)), i]
      end
    end

    # A photo that comes to be taken without a look, when the task asks for what only a look can tell.
    def proven!(photo, bytes)
      return unless @judge&.strict? && bytes && @vectors[photo.name].nil?
      return if photo.checked && photo.person && @task.not_seen['strange'].empty?
      raise Error, 'not looked at' if (@late += 1) > PhotoFinder.config.glances

      vector = begin
        @eyes.picture(bytes)
      rescue StandardError => e
        blind(photo, e)
        nil
      end
      @vectors[photo.name] = vector
      return unless vector

      nobody = @judge.somebody!(vector)
      wrong = @judge.strange(vector) || nobody or return
      photo.doubt = wrong
      photo.sure = false
    end

    # [[photo, its vector or nil]]; the vectors are kept, for the same photos come for the like tasks.
    def glances(photos)
      known = photos.to_h { |photo| [photo, Glances.read(@eyes, photo.name)] }
      copies(known.select { |_, vector| vector.nil? }.keys).each do |photo, bytes|
        known[photo] = bytes && @eyes.picture(bytes)
        Glances.write(@eyes, photo.name, known[photo]) if known[photo]
      rescue StandardError => e
        blind(photo, e)
      end
      known.reject { |photo, _| @verdicts.key?(photo.name) }.to_a
    end

    # The small copies side by side.
    def copies(photos)
      queue = Queue.new
      photos.each { queue << _1 }
      queue.close
      found = {}
      lock = Mutex.new
      Array.new([THREADS, photos.size].min) do
        Thread.new do
          while (photo = queue.pop)
            bytes = Banks.wrapped { copy(photo) }
            lock.synchronize { found[photo] = bytes }
          end
        end
      end.each(&:join)
      photos.map { [_1, found[_1]] }
    end

    # What there is to look at without loading the whole file from a host.
    def copy(photo)
      return whole(photo) if photo.path && photo.thumb.nil? && photo.source.nil?

      small(photo) || (whole(photo) if photo.source && photo.url.nil?)
    rescue Error, SystemCallError
      nil
    end

    # The vectors of the pictures looked at before: in the memory of the process, and in the store of the application when it
    # has one. Only of our own model: another may give anything.
    module Glances
      MONTH = 30 * 24 * 60 * 60
      WHOLE = 32_767.0

      module_function

      def memory = @memory ||= Store::Memory.new

      def read(eyes, name)
        return unless kept?(eyes)

        key = key(name)
        packed = memory.read(key) || lasting { _1.read(key) } or return
        packed.unpack1('m').unpack('s<*').map { _1 / WHOLE }
      end

      def write(eyes, name, vector)
        return unless kept?(eyes)

        packed = [vector.map { (_1 * WHOLE).round }.pack('s<*')].pack('m0')
        memory.write(key(name), packed)
        lasting { _1.write(key(name), packed, expires_in: MONTH) }
      end

      def key(name) = "photo_finder:eye:#{Sight::COMMIT[0, 8]}:#{Digest::SHA256.hexdigest(name)}"
      def kept?(eyes) = defined?(Sight) && eyes.is_a?(Sight)

      # The memory that keeps the limits of the banks has no room for them.
      def lasting
        PhotoFinder.config.with_store { |store| yield store unless store.is_a?(Store::Memory) }
      end
    end
  end
end
