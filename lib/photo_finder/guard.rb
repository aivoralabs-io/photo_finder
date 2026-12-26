# frozen_string_literal: true

module PhotoFinder
  # Looks at the start whether a person must be asked for keys: too few banks work, or of some nobody has said whether to do
  # without. It asks no network, never raises, and speaks once a week, not at each process.
  module Guard
    WEEK = 7 * 24 * 60 * 60

    module_function

    # The banks nobody has decided of.
    def undecided = Keys.asked.select { Keys.state(_1) == :undecided }

    # The banks of everyday things that work now.
    def working = Keys.named.select { _1.on? && _1.good_for.include?(:common) }

    # Those a person should look at; empty — all is well.
    def banks
      return [] unless PhotoFinder.config.guard

      working.size < PhotoFinder.config.enough ? Keys.asked.reject { Keys.state(_1) == :ready } : undecided
    end

    # where: the address of the page of keys, or the command that opens it. The banks it spoke of, or nil.
    def call(where:, once: nil)
      found = banks
      return if found.empty? || spoken?(once)

      PhotoFinder.log(:warn, "no key for #{found.map(&:title).join(', ')}: give it, or say that it is not needed, at #{where}")
      PhotoFinder.config.on_attention&.call(found)
      found
    rescue StandardError => e
      PhotoFinder.log(:warn, "the guard: #{e.class}")
      nil
    end

    # once: the store all the processes share, when it is not that of the settings.
    def spoken?(once = nil)
      count = ->(store) { store.increment("#{Rests::PREFIX}:guard", 1, expires_in: WEEK) }
      (once ? count.call(once) : Rests.store(&count)).to_i > 1
    end
  end
end
