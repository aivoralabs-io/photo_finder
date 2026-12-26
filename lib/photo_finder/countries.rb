# frozen_string_literal: true

module PhotoFinder
  # Which countries a text names: by their names, those of their people and of their towns. Only the words of the source of a
  # photo are asked, never the picture: what somebody looks like says nothing of a country.
  #
  #   config.countries = { 'ukraine' => { towns: %w[drohobych], uk: %w[львів київ] }, 'transnistria' => %w[tiraspol] }
  #
  # What is told is added to the names the gem brings (countries.yml); a country it does not know is one more.
  class Countries
    KNOWN = YAML.safe_load_file(File.join(__dir__, 'countries.yml')).freeze
    ACCENTS = %w[áàâäãåāăąéèêëēęíìîïīóòôöõøōúùûüūñńçćčśšşžźżłťğ aaaaaaaaaeeeeeeiiiiiooooooouuuuunncccssszzzltg].freeze

    # of a part of the world
    REGIONS = %w[asian african arab arabic european latino latina hispanic slavic caucasian].freeze

    @lock = Mutex.new

    class << self
      # With those of the settings; made again only when they are changed.
      def current
        own = PhotoFinder.config.countries
        @lock.synchronize do
          @current = nil unless @of == own.hash
          @of = own.hash
          @current ||= new(own)
        end
      end
    end

    # own: { country => [words] } or { country => { anything => [words] } }
    def initialize(own = {})
      all = own.to_h.each_with_object(KNOWN.dup) do |(name, words), known|
        name = name.to_s.downcase.strip
        known[name] = [name, *known[name], *(words.is_a?(Hash) ? words.values.flatten : words)]
      end
      # { the first word => [[all the words, the country]] }
      @starts = Hash.new { [] }
      all.each do |name, words|
        words.map { split(_1) }.uniq.each { |some| @starts[some.first] += [[some, name]] if some.any? }
      end
    end

    # The country meant by any of its names; nil — there is no such.
    def key(name)
      words = split(name)
      @starts[words.first].find { |some, _| some == words }&.last
    end

    # Whether the words name a people or somebody of it: 'chinese', 'an african woman', but not 'an american flag'. A picture is
    # never compared with such.
    def people?(words)
      said = split(words)
      REGIONS.include?(said.join(' ')) || !key(words).nil? ||
        (Words.somebody?(words) && (named(words).any? || said.intersect?(REGIONS)))
    end

    # { country => the words that name it } of the text: { 'ukraine' => ['lviv', 'ukrainian'] }.
    def words(text)
      said = split(text)
      said.each_with_index.with_object({}) do |(word, i), found|
        @starts[word].each { |words, name| found[name] = [*found[name], words.join(' ')].uniq if said[i, words.size] == words }
      end
    end

    # All the countries the text names.
    def named(text) = words(text).keys

    private

    def split(text)
      text = text.to_s.downcase
      text = text.tr(*ACCENTS) unless text.ascii_only?
      text.gsub(/['’]s\b/, '').scan(/[[:alnum:]]+/)
    end
  end
end
