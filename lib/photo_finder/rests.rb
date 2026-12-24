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

    # Counts one more request; nil — it is within the limits, else the seconds till there is room. A window is counted whole, so
    # half the limit is taken: two windows side by side never give more than it.
    def full(key, limits)
      limits.filter_map do |requests, seconds|
        now = Time.now.to_i
        asked = store { _1.increment("#{PREFIX}:#{key}:#{seconds}:#{now / seconds}", 1, expires_in: seconds * 2) }
        seconds - (now % seconds) if asked.to_i > [requests / 2, 1].max
      end.max
    end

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

    def told!(key, what)
      store { _1.write("#{PREFIX}:#{key}:last", "#{Time.now.utc.strftime('%F %T')} UTC: #{what}", expires_in: 30 * LONGEST) }
    end

    def last(key) = store { _1.read("#{PREFIX}:#{key}:last") }

    # What the block gives, kept for the seconds.
    def kept(name, seconds)
      key = "#{PREFIX}:answer:#{Digest::SHA256.hexdigest(name)}"
      known = store { _1.read(key) }
      return JSON.parse(known) if known

      yield.tap { |answer| store { _1.write(key, JSON.generate(answer), expires_in: seconds) } }
    end

    def store
      yield PhotoFinder.config.store
    rescue StandardError => e
      PhotoFinder.log(:warn, "the store: #{e.class}")
      nil
    end
  end
end
