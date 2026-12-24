# frozen_string_literal: true

module PhotoFinder
  # What is known of the banks between the requests: how many went to one in its window of time, which rests and till when, what
  # it answered last. While the store does not answer the banks are asked without it.
  module Rests
    PREFIX = 'photo_finder'
    SLOW = 60
    BUSY = 300
    REFUSED = 3600
    LONGEST = 24 * 60 * 60

    module_function

    COUNTING = Mutex.new
    # the parts a window of time is counted by
    PARTS = 10
    # so much of a limit is used: our clock is not that of the bank
    USED = 0.95

    # Counts one more request; nil — it is within the limits, else the seconds till there is room, and it is not counted.
    # One at a time: two that come to the last place together would both be sent away.
    def full(key, limits) = COUNTING.synchronize { count(key, limits) }

    def count(key, limits)
      now = Time.now.to_i
      mine = limits.map { |_, seconds| [place(key, seconds, now / part(seconds)), seconds + (part(seconds) * 2)] }
      mine.each { |name, seconds| store { _1.increment(name, 1, expires_in: seconds) } }
      waits = limits.filter_map { |requests, seconds| till_room(key, requests, seconds, now) }
      return if waits.empty?

      mine.each { |name, seconds| store { _1.increment(name, -1, expires_in: seconds) } }
      waits.max
    end

    # How much of the limits is left, 0 to 1; nothing is counted.
    def room(key, limits)
      return 0 if rest(key)

      limits.map do |requests, seconds|
        [1 - (counts(key, seconds, Time.now.to_i).sum / allowed(requests).to_f), 0].max
      end.min || 1
    end

    # The window slides by parts: the present one and as many before it as the time holds, so that any window of the bank lies
    # inside of what is counted. Each request is counted before it is made, so processes side by side do not go over either.
    def counts(key, seconds, now)
      first = now / part(seconds)
      (0..(seconds / part(seconds).to_f).ceil).map { |i| [store { _1.read(place(key, seconds, first - i)) }.to_i, 0].max }
    end

    # nil — there is room; else the seconds till so many of the oldest parts are out that there is.
    def till_room(key, requests, seconds, now)
      counts = counts(key, seconds, now)
      over = counts.sum - allowed(requests)
      return unless over.positive?

      i = counts.size
      over -= counts[i -= 1] while over.positive? && i.positive?
      (((now / part(seconds)) - i + counts.size) * part(seconds)) - now
    end

    def part(seconds) = [seconds / PARTS, 1].max
    def allowed(requests) = [(requests * USED).floor, 1].max
    def place(key, seconds, number) = "#{PREFIX}:#{key}:#{seconds}:#{number}"

    def rest!(key, seconds, why)
      seconds = seconds.to_i.clamp(1, LONGEST)
      store { _1.write("#{PREFIX}:#{key}:rest", { 'till' => Time.now.to_i + seconds, 'why' => why.to_s }, expires_in: seconds) }
    end

    # { 'till' => seconds since 1970, 'why' => '429' } while it rests.
    def rest(key)
      told = store { _1.read("#{PREFIX}:#{key}:rest") }
      told if told && told['till'].to_i > Time.now.to_i
    end

    # Its key was changed: a refusal of the one before says nothing of it.
    def forget!(key) = store { _1.delete("#{PREFIX}:#{key}:rest") }

    # Whether it happens for the first time in a while.
    def first!(key, what) = store { _1.increment("#{PREFIX}:#{key}:#{what}", 1, expires_in: BUSY * 2) }.to_i <= 1

    def told!(key, what)
      store { _1.write("#{PREFIX}:#{key}:last", "#{Time.now.utc.strftime('%F %T')} UTC: #{what}", expires_in: 30 * LONGEST) }
    end

    def last(key) = store { _1.read("#{PREFIX}:#{key}:last") }

    def kept(name) = store { _1.read(answer(name)) }&.then { JSON.parse(_1) }
    def keep(name, rows, seconds) = store { _1.write(answer(name), JSON.generate(rows), expires_in: seconds) }
    def answer(name) = "#{PREFIX}:answer:#{Digest::SHA256.hexdigest(name)}"

    def store
      yield PhotoFinder.config.store
    rescue StandardError => e
      PhotoFinder.log(:warn, "the store: #{e.class}")
      nil
    end
  end
end
