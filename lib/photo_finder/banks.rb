# frozen_string_literal: true

require_relative 'bank'

module PhotoFinder
  # The banks known and which of them are asked for the words.
  module Banks
    ORDER = %i[pixabay openverse wikimedia cleveland met rijksmuseum smk smithsonian europeana wellcome nasa gbif phylopic].freeze

    # Photos enough for one search.
    COUNT = 9
    Answer = Struct.new(:value, :error)

    @known = {}

    module_function

    # Adds a bank of your own, or one instead of ours: a class of PhotoFinder::Bank. It is asked when config.banks names it.
    def register(bank)
      bank = bank.new
      @known = @known.merge(bank.key => bank)
      bank.key
    end

    # Those of the order of the settings first, then those left out.
    def all = [*PhotoFinder.config.banks.filter_map { self[_1] }, *@known.values].uniq

    def [](key) = @known[key.to_sym]

    # The names of all the keys, and of the way to reach whoever runs the program.
    def names = [*@known.values.flat_map(&:env), 'WIKIMEDIA_CONTACT'].uniq

    # Those asked, in rounds: the next one only when those before it have too few. Art, history and space are asked of their own
    # banks first; of nature the common ones know more.
    def rounds(words, kind: 'photo')
      subjects = Words.subjects(words) | [kind.to_sym]
      on = all.select { _1.on? && _1.good_for.intersect?(subjects) }
      special, common = on.partition { !_1.good_for.include?(:common) }
      first, last = special.partition { (_1.good_for & subjects).intersect?(Words::FIRST) }
      spare, common = common.partition(&:spare)
      [first + common + last, spare].reject(&:empty?)
    end

    # The photos the block lets in, the banks in their order, and what went wrong: [photos, errors].
    def photos(words, task)
      found = []
      errors = []
      rounds(words, kind: task.kind).each do |banks|
        together(banks) { |bank| bank.photos(words, task) }.each do |answer|
          answer.error ? errors << answer.error : found.concat(answer.value.select { yield _1 })
        end
        break if found.size >= COUNT
      end
      errors.each { PhotoFinder.log(:info, _1.message) }
      [found, errors]
    end

    # What each says, in the order given. One still silent at the end of the time rests; what it says later is kept for the next
    # search.
    def together(banks)
      ends = PhotoFinder.now + PhotoFinder.config.within
      threads = banks.map do |bank|
        Thread.new do
          Thread.current.report_on_exception = false
          Thread.current[:photo_finder_till] = ends
          answer(bank) { wrapped { yield bank } }
        end
      end
      banks.zip(threads).map do |bank, thread|
        next thread.value if thread.join([ends - PhotoFinder.now, 0].max)

        Rests.rest!(bank.key, Rests::SLOW, 'slow')
        Answer.new(nil, Busy.new("#{bank.key}: no answer in #{PhotoFinder.config.within} s"))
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
