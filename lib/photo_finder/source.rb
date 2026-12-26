# frozen_string_literal: true

module PhotoFinder
  # What a source of photos of your own may be made from: your library, a folder, a bank we do not know. Only search is needed; an
  # object of any class that has it will do, a block too. See docs/custom_sources.md.
  #
  #   class Shelf < PhotoFinder::Source
  #     def search(ask) = Cup.where(tag: ask.words).map { { id: _1.id, path: _1.path, about: _1.tags, licence: 'cc0' } }
  #   end
  #   PhotoFinder.config.sources.register(:shelf, Shelf.new, priority: 10)
  class Source
    # words: what is looked for now, in English; phrases: all that the task has, the thing first; shape: wide | tall | square |
    # any; country: only photos of it are wanted now, a key as 'ukraine'; nil — any; person: true — somebody must be on it,
    # false — nobody may, nil — it is all the same; count: more of them are not looked through; credit: whether one that asks
    # for a credit will do; seconds: so long is waited; task: the whole Task
    # rubocop:disable-next Lint/StructNewOverride -- count is what is asked for
    Ask = Struct.new(:words, :phrases, :shape, :min_width, :min_height, :country, :person, :count, :credit, :seconds, :task,
                     keyword_init: true)

    # What a photo may tell of itself. Needed: licence, about or tags, and url, path or a file given by file(photo).
    # id: yours, it comes back with the photo; bank: where it is from at first; about, tags: what is on it, in English;
    # country: where it was taken, country_by: the words that say so; person: whether somebody is on it; look: its print, hex;
    # checked: a person looked at it, see Sources#register
    FIELDS = %w[id bank url thumb path width height author licence page about tags credit year look place country country_by
                person checked].freeze

    # An Array of Hash (or of Photo), the best first.
    def search(_ask) = raise(NotImplementedError, "#{self.class}#search")

    # false — it is not there now: no key, nothing in it. Asked each time, so let it ask no network.
    def ready? = true

    # The names of the licences of yours that ask for no credit, beside cc0 and pdm.
    def licences = []

    # The bytes of the picture and of its small copy; nil — they are at the address the photo told.
    def file(_photo) = nil
    def small(_photo) = nil

    # The photo is good and goes to whoever asked; false — it may not: the next one is taken.
    def taken(_photo, _task) = true

    # A photo that was taken is not used after all: another came instead of it, or it could not be written.
    def released(_photo, _task) = nil

    # A photo of this source was passed by, and why.
    def refused(_photo, _task, _reason) = nil

    # The photos no source and no bank may give: addresses of pages, or { page:, look: }.
    def banned = []

    # A source of one block.
    class Block < Source
      attr_reader :block

      def initialize(block)
        @block = block
        super()
      end

      def search(ask) = @block.call(ask)
    end
  end
end
