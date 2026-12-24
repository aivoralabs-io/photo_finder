# frozen_string_literal: true

module PhotoFinder
  # What the words of a task ask for (in English, as the banks are asked): which banks know it, and whether a photo is of that
  # very thing.
  module Words
    # the words that call a bank of the subject
    SUBJECTS = {
      art: %w[painting sculpture engraving etching lithograph watercolour watercolor fresco artwork masterpiece baroque
              renaissance impressionism museum tapestry woodcut],
      history: %w[history historical historic ancient medieval antique archival archive vintage century archaeology],
      nature: %w[species wildlife botanical bird butterfly beetle insect mushroom fungus herb wildflower mammal reptile amphibian
                 moss lichen],
      space: %w[planet galaxy nebula astronaut spacecraft satellite moon mars orbit telescope asteroid],
      silhouette: %w[silhouette]
    }.freeze
    # asked of their own banks before the common ones
    FIRST = %i[art history space silhouette].freeze
    # what follows them says where the thing is, not what it is
    PLACES = %w[on in at with near by for under over against from inside beside].freeze
    SMALL = %w[a an the of and or].freeze
    # the least score of a photo that is taken
    LEAST = 0.7

    IRREGULAR = {
      'men' => 'man', 'women' => 'woman', 'people' => 'person', 'children' => 'child', 'feet' => 'foot', 'teeth' => 'tooth',
      'geese' => 'goose', 'mice' => 'mouse', 'knives' => 'knife', 'wives' => 'wife', 'leaves' => 'leaf', 'loaves' => 'loaf',
      'shelves' => 'shelf', 'bookshelves' => 'bookshelf', 'halves' => 'half', 'wolves' => 'wolf', 'calves' => 'calf',
      'scarves' => 'scarf', 'buses' => 'bus', 'lenses' => 'lens', 'shoes' => 'shoe', 'cookies' => 'cookie', 'movies' => 'movie',
      'pies' => 'pie', 'ties' => 'tie', 'fungi' => 'fungus', 'cacti' => 'cactus'
    }.freeze
    SAME = %w[lens glasses scissors jeans news series species canvas gas christmas].freeze

    module_function

    def subjects(words)
      there = stems(words)
      [:common, *SUBJECTS.select { |_, calls| calls.any? { there.include?(singular(_1)) } }.keys]
    end

    # Whether what the bank says of the photo (its title and tags) names the thing: the thing itself and half of what is said
    # of it. A jug is not a cup, whatever else the two have in common.
    def shows?(about, words)
      said = stems(about)
      thing, *rest = thing(words)
      return true if thing.nil?

      said.include?(thing) && rest.count { said.include?(_1) } >= (rest.size / 2.0).ceil
    end

    # How sure it is, 0 to 1, that the photo is of the very thing: 0 without the thing itself or without half of what is said of
    # it; a thing named among the first words is likelier the subject than the background.
    def score(about, words)
      thing, *rest = thing(words)
      return 0 if thing.nil? || !shows?(about, words)

      said = list(about)
      share = rest.empty? ? 1.0 : rest.count { said.include?(_1) } / rest.size.to_f
      (0.5 + (0.4 * share) + (said.first(6).include?(thing) ? 0.1 : 0)).round(2)
    end

    # [the thing, what is said of it]: 'white cup of coffee on a wooden table' — cup; white, coffee
    def thing(words)
      core = split(words)
      core = core.take(core.index { PLACES.include?(_1) } || core.size) if core.first && !PLACES.include?(core.first)
      head = (core.take(core.index('of') || core.size) - SMALL).last or return []
      [singular(head), *(core - SMALL - [head]).map { singular(_1) }.uniq]
    end

    # Whether every word of any of the phrases is there.
    def names?(about, phrases)
      said = stems(about)
      Array(phrases).any? { |phrase| (words = list(phrase)).any? && words.all? { said.include?(_1) } }
    end

    def split(text) = text.to_s.downcase.scan(/[[:alnum:]]+/)
    def list(text) = split(text).map { singular(_1) }
    def stems(text) = list(text).to_set

    def singular(word)
      return IRREGULAR[word] if IRREGULAR.key?(word)
      return word if word.size < 4 || SAME.include?(word) || word.match?(/(ss|us|is)\z/)

      case word
      when /[^aeiou]ies\z/ then word.sub(/ies\z/, 'y')
      when /(ss|x|ch|sh|zz|[^aeiou]o)es\z/ then word.delete_suffix('es')
      else word.delete_suffix('s')
      end
    end
  end
end
