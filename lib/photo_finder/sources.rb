# frozen_string_literal: true

module PhotoFinder
  # The sources an application adds to the banks, and the order in which all are asked.
  #
  #   config.sources.register(:my_library, MyLibrary.new, priority: 10, checked: true)
  #   config.sources.register(:shelf, priority: -5) { |ask| [{ path: '/…/cup.jpg', about: 'cup', licence: 'cc0' }] }
  #   config.sources.prioritize(:wikimedia, 5)
  #   config.sources.off(:nasa)
  #
  # The higher the priority the sooner; the banks have 0. Those of one priority are a tier, and the next tier is asked only when
  # the one before has too few good photos for the words, see enough.
  class Sources
    include Enumerable

    # An object with search from what was given: itself, its class, or a block.
    def self.made(source)
      return source if source.respond_to?(:search)
      return made(source.new) if source.is_a?(Class)

      source.respond_to?(:call) ? Source::Block.new(source) : source
    end

    KEY = /\A[a-z][a-z0-9_]*\z/

    # together: true — all are asked at once and the best photo of all is taken; it costs a request to each.
    # enough: so many good photos for the words are gathered before one is chosen
    attr_accessor :together, :enough

    def initialize(config)
      @config = config
      @entries = {}
      @priorities = {}
      @enough = 1
    end

    # source: an object with search(ask), its class, or a block; see Source. One of the same name takes the place of the other.
    # priority: the higher the sooner; within: seconds it is waited for; checked: a person looked at each of its photos, so the
    # model does not when the words fit; the licence, the size and the country are asked all the same.
    # keep: seconds its answers are kept; limits: [[requests, seconds], …]; good_for: as of a bank; title: for a person
    def register(key, source = nil, priority: 0, **told, &block)
      key = key.to_sym
      raise ArgumentError, "a name in small letters, not #{key}" unless key.match?(KEY)
      raise ArgumentError, "#{key} is a bank: take another name" if Banks.bank?(key)

      source = Sources.made(source || block)
      raise ArgumentError, "#{key}: a source needs search(ask)" unless source.respond_to?(:search)

      @entries = @entries.merge(key => Entry.new(key, source, **told))
      prioritize(key, priority)
      key
    end

    def unregister(key)
      @entries = @entries.except(key.to_sym)
      @priorities.delete(key.to_sym)
    end

    def [](key) = key && @entries[key.to_sym]
    def each(&) = @entries.values.sort_by.with_index { |one, i| [-one.priority, i] }.each(&)

    # Of a source or of a bank.
    def prioritize(key, priority) = @priorities[known!(key)] = Integer(priority)
    def priority(key) = @priorities.fetch(key.to_sym, 0)

    def off(key) = switch(key, false)
    def on(key) = switch(key, true)

    # { names: the pages and addresses, looks: the prints } of what no source may give.
    def banned
      rows = select(&:on).flat_map(&:banned)
      { names: rows.flat_map { _1.values_at('page', 'url', 'path') }.compact.to_set, looks: rows.filter_map { _1['look'] } }
    end

    # about: of a Result that is not used after all.
    def released(about) = self[about['source']]&.released(Photo.of(about.except('look')), Task.new(about['task']))

    private

    def known!(key)
      key = key.to_sym
      raise ArgumentError, "no source #{key}" unless @entries.key?(key) || Banks.bank?(key)

      key
    end

    def switch(key, on)
      key = known!(key)
      return @entries[key].on = on if @entries.key?(key)

      banks = @config.banks.map(&:to_sym)
      @config.banks = on ? banks | [key] : banks - [key]
    end
  end
end

require_relative 'sources/entry'
