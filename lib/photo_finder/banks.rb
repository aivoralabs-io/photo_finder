# frozen_string_literal: true

require_relative 'bank'

module PhotoFinder
  # The banks known and which of them are asked for the words.
  module Banks
    ORDER = %i[pixabay openverse wikimedia cleveland met rijksmuseum smk smithsonian europeana wellcome nasa gbif phylopic].freeze

    Answer = Struct.new(:value, :error)
    COUNTING = Mutex.new

    @known = {}
    @requests = Hash.new(0)
    @answered = Hash.new(0)
    @missed = Hash.new(0)

    module_function

    # Adds a bank of your own, or one instead of ours: a class of PhotoFinder::Bank. It is asked when config.banks names it.
    def register(bank)
      bank = bank.new
      @known = @known.merge(bank.key => bank)
      bank.key
    end

    # The sources of the application, those of the order of the settings, then those left out; by priority.
    def all
      banks = [*PhotoFinder.config.banks.filter_map { self[_1] }, *@known.values].uniq
      [*PhotoFinder.config.sources, *banks].sort_by.with_index { |one, i| [-one.priority, i] }
    end

    def [](key) = @known[key.to_sym]
    def bank?(key) = @known.key?(key.to_sym)

    # The names of all the keys, and of the way to reach whoever runs the program.
    def names = @known.values.flat_map { |bank| bank.fields.map { _1[:name] } }.uniq

    # Those good for the words, in the order of the groups they are asked in.
    def groups(words, kind: 'photo') = tiers(words, kind: kind).flatten(1)

    # Those good for the words by priority, and in each tier in groups: the next group only when the one before has nothing
    # good. Art, history and space are asked of their own banks first; of nature the common ones know more.
    def tiers(words, kind: 'photo')
      subjects = Words.subjects(words) | [kind.to_sym]
      on = all.select { _1.on? && _1.good_for.intersect?(subjects) }
      return [[on]] if PhotoFinder.config.sources.together

      on.chunk_while { |one, other| one.priority == other.priority }.map { grouped(_1, subjects) }
    end

    def grouped(banks, subjects)
      special, common = banks.partition { !_1.good_for.include?(:common) }
      first, last = special.partition { (_1.good_for & subjects).intersect?(Words::FIRST) }
      spare, common = common.partition(&:spare)
      [first, common, last, spare].reject(&:empty?)
    end

    # The answers one after another, till the block has enough and leaves: what was asked before first, as it costs nothing, then
    # of each group the bank with the most room and luck, so that the load is spread and a site gets the sum of the limits.
    # One without room or at rest is passed by at once. The block is given photos and the error, one of them nil.
    # Tier by tier, see Sources; together — all at once.
    def each_answer(words, task, country = nil, &)
      tiers([words, country].compact.join(' '), kind: task.kind).each do |groups|
        groups = groups.map { |banks| banks.reject { _1.credit == :always } } unless task.credit?
        next groups.each { |banks| at_once(banks, words, task, country, &) } if PhotoFinder.config.sources.together

        one_by_one(groups, words, task, country, &)
      end
    end

    # The answers of all of them as one, and then the errors of those that gave none.
    def at_once(banks, words, task, country)
      answers = together(banks) { _1.photos(words, task, country) }
      answers.filter_map(&:error).each do |error|
        PhotoFinder.log(:info, error.message)
        yield nil, error
      end
      found = answers.filter_map(&:value).flatten
      yield found, nil if found.any?
    end

    def one_by_one(groups, words, task, country)
      left = groups.map do |banks|
        banks.reject { |bank| bank.known(words, task, country)&.then { |photos| yield(photos, nil) || true } }
      end
      left.each do |banks|
        until banks.empty?
          bank = banks.each_with_index.max_by { |one, i| [one.room * luck(one.key), -i] }.first
          banks -= [bank]
          answer = together([bank]) { _1.photos(words, task, country) }.first
          answer.error ? PhotoFinder.log(:info, answer.error.message) : COUNTING.synchronize { @answered[bank.key] += 1 }
          yield answer.value, answer.error
          missed!(bank.key) unless answer.error # else the block would have left
        end
      end
    end

    # How often its answers had what was looked for, 0 to 1, as this process saw; a new bank is trusted.
    def luck(key) = COUNTING.synchronize { 1 - (@missed[key] / (@answered[key] + 2.0)) }
    def missed!(key) = COUNTING.synchronize { @missed[key] += 1 }

    def forget! = COUNTING.synchronize { [@requests, @answered, @missed].each(&:clear) }

    # Requests made by this process, by bank.
    def requests = COUNTING.synchronize { @requests.dup }
    def count!(key) = COUNTING.synchronize { @requests[key] += 1 }

    # What each says, in the order given. One still silent at the end of the time rests; what it says later is kept for the next
    # search.
    def together(banks)
      began = PhotoFinder.now
      limit = ->(bank) { bank.within || PhotoFinder.config.within }
      threads = banks.map do |bank|
        Thread.new do
          Thread.current.report_on_exception = false
          Thread.current[:photo_finder_till] = began + limit.call(bank)
          answer(bank) { wrapped { yield bank } }
        end
      end
      banks.zip(threads).map do |bank, thread|
        next thread.value if thread.join([began + limit.call(bank) - PhotoFinder.now, 0].max)

        Rests.rest!(bank.key, Rests::SLOW, 'slow')
        Answer.new(nil, Busy.new("#{bank.key}: no answer in #{limit.call(bank)} s"))
      end
    end

    def wrapped(&) = PhotoFinder.config.wrap_thread ? PhotoFinder.config.wrap_thread.call(&) : yield

    # Whatever happens in one bank stays in it.
    def answer(bank)
      Answer.new(yield, nil)
    rescue Error => e
      Answer.new(nil, e)
    rescue StandardError => e
      Answer.new(nil, Error.new("#{bank.key}: #{e.class}"))
    end
  end
end

Dir[File.join(__dir__, 'banks', '*.rb')].each { require _1 }
