# frozen_string_literal: true

module PhotoFinder
  # What the words of a task ask for (in English, as the banks are asked): which banks know it, and how sure it is that a
  # photo shows that very thing, by what the bank says of it.
  #
  # 'black leather derby shoes on a shelf': the thing — shoe; it must be named, and so must all that makes it what it is
  # (derby) and its colour (black); leather is well to have, and so is the shelf, where it stands.
  module Words
    # the words that call a bank of the subject
    SUBJECTS = {
      art: %w[painting sculpture engraving etching lithograph watercolour watercolor fresco artwork masterpiece baroque
              renaissance impressionism museum tapestry woodcut],
      history: %w[history historical historic ancient medieval antique archival archive century archaeology],
      nature: %w[species wildlife botanical bird butterfly beetle insect mushroom fungus herb wildflower mammal reptile amphibian
                 moss lichen],
      space: %w[planet galaxy nebula astronaut spacecraft satellite moon mars orbit telescope asteroid],
      silhouette: %w[silhouette]
    }.freeze
    # asked of their own banks before the common ones
    FIRST = %i[art history space silhouette].freeze
    # what follows them says where the thing is, not what it is
    PLACES = %w[on in at with near by for under over against from inside beside behind].freeze
    SMALL = %w[a an the of and or].freeze
    COLOURS = %w[black white gray red blue green yellow orange pink purple violet brown beige golden silver burgundy navy
                 turquoise maroon crimson].freeze
    # a colour that may stand for the one asked
    ALIKE = { 'burgundy' => %w[maroon], 'maroon' => %w[burgundy], 'navy' => %w[blue], 'violet' => %w[purple],
              'purple' => %w[violet], 'crimson' => %w[red] }.freeze
    # what is said of a thing without making it another one: size, age, matter, look
    LOOSE = %w[small little big large tall short long wide narrow thin thick round old new young vintage retro antique ancient
               modern rustic classic traditional plain simple single beautiful nice cozy comfortable elegant fresh empty full
               open closed clean dirty bright dark light warm hot cold soft real homemade handmade handwritten wooden wood
               leather suede wool woolen felt rubber metal stone plastic paper cotton glass lined double set].freeze

    # the least score of a photo that is taken; under GOOD it is taken only when no other words of the task give a better one
    LEAST = 0.7
    GOOD = 0.93
    # never on a site unless asked for
    NEVER = %w[blood bloody horror crime gore corpse nude naked nudity erotic lingerie bdsm fetish weapon gun rifle pistol
               war dead death suicide drug cannabis marijuana swastika].freeze
    # seldom what is meant unless asked for
    SELDOM = %w[baby child toddler infant toy doll wedding bride groom halloween christmas easter cosplay landmark london paris
                eiffel colosseum illustration cartoon clipart render rendering cgi mockup wallpaper collage meme chroma
                unidentified documentary flag souvenir art homeless poverty beggar slum tribal ruin
                amphitheater abandoned derelict decay].freeze
    # a picture that is not a photo, or a very old one: only for a task of art or history
    DRAWN = %w[painting drawing sketch engraving etching lithograph woodcut daguerreotype ambrotype tintype artwork statue
               sculpture figurine poster stamp].freeze
    # an old picture, a copy of one or one without colour: it loses to any of today, unless the task asks for such
    ARCHIVE = ['scan', 'scanned', 'monochrome', 'sepia', 'victorian', 'archive', 'archival', 'embroidery', 'sampler',
               'needlework', 'postcard', 'stereograph', 'stereoscopic', 'halftone', 'albumen', 'glass negative', 'glass plate',
               'lantern slide', 'photographic print', 'silver print', 'art print', 'old photo', 'historical image',
               'historical photograph', 'library of congress', 'bain news service'].freeze
    ASKS_OLD = %w[old vintage retro antique ancient historic historical history medieval monochrome sepia victorian archive
                  archival century].freeze
    # a photo made before it is an old one
    MODERN = 1990
    # a year of that time in the title, but not a number of a file or a size
    OLD_YEAR = /(?<!img |dsc |dscn |dscf |\w|\.|-)(1[4-8]\d\d|19[0-8]\d)s?(?![\w.]|-\d|\s?(?:px|x\s|×))/
    AGED = 0.25
    PERSONS = %w[person man woman girl boy model couple portrait].freeze
    # a kitchen is a room, and not what is cooked there
    ROOMS = %w[kitchen bedroom bathroom].freeze
    HOME = %w[interior room house home furniture cabinet apartment decor design].freeze

    # one word for those that mean the same
    SAME_AS = {
      'theatre' => 'theater', 'amphitheatre' => 'amphitheater', 'grey' => 'gray', 'tyre' => 'tire', 'lift' => 'elevator',
      'couch' => 'sofa', 'math' => 'mathematics',
      'maths' => 'mathematics', 'jewellery' => 'jewelry', 'elderly' => 'senior', 'aged' => 'age', 'mens' => 'man',
      'menswear' => 'man', 'womens' => 'woman', 'womenswear' => 'woman', 'lady' => 'woman', 'female' => 'woman', 'male' => 'man',
      'automobile' => 'car', 'bike' => 'bicycle', 'gold' => 'golden', 'store' => 'shop', 'indoor' => 'interior',
      'indoors' => 'interior', 'pullover' => 'sweater', 'aeroplane' => 'airplane', 'kid' => 'child',
      'grayscale' => 'monochrome'
    }.freeze
    # a word that stands for many; a thing said by one of them is named
    MANY = {
      'person' => %w[person man woman girl boy child crowd human couple family],
      'child' => %w[child kid baby toddler infant boy girl]
    }.freeze
    IRREGULAR = {
      'men' => 'man', 'women' => 'woman', 'people' => 'person', 'children' => 'child', 'feet' => 'foot', 'teeth' => 'tooth',
      'geese' => 'goose', 'mice' => 'mouse', 'knives' => 'knife', 'wives' => 'wife', 'leaves' => 'leaf', 'loaves' => 'loaf',
      'shelves' => 'shelf', 'bookshelves' => 'bookshelf', 'halves' => 'half', 'wolves' => 'wolf', 'calves' => 'calf',
      'scarves' => 'scarf', 'buses' => 'bus', 'lenses' => 'lens', 'shoes' => 'shoe', 'cookies' => 'cookie', 'movies' => 'movie',
      'pies' => 'pie', 'ties' => 'tie', 'fungi' => 'fungus', 'cacti' => 'cactus'
    }.freeze
    SAME = %w[lens glasses scissors jeans news series species canvas gas christmas].freeze

    # must: every one is to be named, the thing first; colours: of them the first one named; loose, place: the more the
    # better
    Asked = Struct.new(:must, :colours, :loose, :place, keyword_init: true) do
      def all = must + colours + loose + place
    end

    module_function

    def subjects(words)
      there = stems(words)
      [:common, *SUBJECTS.select { |_, calls| calls.any? { there.include?(one(_1)) } }.keys]
    end

    def shows?(about, words, **) = score(about, words, **) >= LEAST

    # How sure it is, 0 to 1, that the photo is of the very thing. 0 — something that must be named is not, the first colour
    # named is another one, or there is what no site shows. context: words of which one at least must be there; colours: of
    # the thing meant, when these words are a neighbour of it and name none: another colour is refused, silence is not.
    # kind: that of the task; year: when the photo was made; old: whether an old one is as good as any.
    def score(about, words, context: [], colours: [], kind: 'photo', year: nil, old: asks_old?(words, kind))
      asked = asked(words)
      said = places(about)
      meant = asked.all + context.flat_map { list(_1) }
      return 0 unless named?(said, asked, colours) && fit?(about, asked, context) && (NEVER - meant).none? { said.key?(_1) }

      sure = 0.45 + (0.25 * share(asked.loose, said)) + (0.2 * weight(asked.must + asked.colours, said)) +
             (0.1 * share(asked.place, said))
      sure -= AGED if !old && aged?(about, year, meant)
      (sure - doubt(said, meant, kind) - vague(said, asked)).clamp(0, 1).round(2)
    end

    # Whether an old picture is what is asked for.
    def asks_old?(words, kind = 'photo')
      (subjects(words) | [kind.to_sym]).intersect?(%i[art history]) || list(words).intersect?(ASKS_OLD) ||
        words.to_s.match?(OLD_YEAR)
    end

    # Whether it is an old picture, or a copy of one. A photo of today of an old house names its year too, so the words are
    # looked at only when the bank does not tell when the photo was made.
    def aged?(about, year, meant = [])
      return true if year && year < MODERN

      said = stems(about)
      signs.any? { |sign| sign.all? { said.include?(_1) } && (sign - meant).any? } ||
        (year.nil? && about.to_s.downcase.match?(OLD_YEAR))
    end

    def signs = @signs ||= ARCHIVE.map { list(_1) }.freeze

    # All that must be named is, in the right colour.
    def named?(said, asked, colours)
      return false if asked.must.empty? || !asked.must.all? { |word| MANY.fetch(word, [word]).any? { said.key?(_1) } }

      # what names no colour at all is not refused for the colour of the thing meant
      colours = [] unless said.keys.intersect?(COLOURS)
      coloured?(said, asked.colours.any? ? asked.colours : colours)
    end

    # It is of the trade asked, and a room is a room.
    def fit?(about, asked, context)
      (context.empty? || names?(about, context)) && (!ROOMS.include?(asked.must.first) || names?(about, HOME))
    end

    # What is there and was not asked for.
    def doubt(said, meant, kind = 'photo')
      drawn = !(subjects(meant.join(' ')) | [kind.to_sym]).intersect?(%i[art history silhouette]) && (DRAWN - meant).any? do
        said.key?(_1)
      end
      meant += MANY['child'] if meant.include?('child')
      seldom = (SELDOM - meant).count { said.key?(_1) }
      person = !meant.intersect?(PERSONS) && PERSONS.any? { said.fetch(_1, 9) < 5 }
      (drawn ? 0.4 : 0) + (0.2 * [seldom, 2].min) + (person ? 0.1 : 0)
    end

    # Little is said of it, or the thing is named among the last.
    def vague(said, asked) = (said.size < 8 ? 0.05 : 0) + (said.fetch(asked.must.first, 0) > 9 ? 0.15 : 0)

    # Whether every word of any of the phrases is there.
    def names?(about, phrases)
      said = stems(about)
      Array(phrases).any? do |phrase|
        words = list(phrase)
        words.any? && words.all? { |word| MANY.fetch(word, [word]).any? { said.include?(_1) } }
      end
    end

    # Whether a person is named.
    def somebody?(about) = names?(about, %w[person portrait selfie musician worker])

    # What must be named and what may.
    def asked(words)
      core, place = parted(split(words))
      core = core.map { one(_1) }
      colours, rest = core.partition { COLOURS.include?(_1) }
      return Asked.new(must: colours.last(1), colours: [], loose: [], place: place) if rest.empty?

      rest = rest[0..-2] while rest.size > 1 && rest.last == 'set' # 'a table set for dinner'
      loose, must = rest[0..-2].partition { LOOSE.include?(_1) }
      Asked.new(must: [rest.last, *must].uniq, colours: colours.uniq, loose: loose.uniq, place: place)
    end

    # [the words of the thing, the words of its place]. 'loaf of bread' — loaf, bread; 'plumber fixing a sink' — plumber, sink.
    def parted(words)
      at = words.index { PLACES.include?(_1) }
      core = at&.positive? ? words.take(at) : words
      place = words.drop(core.size) - PLACES - SMALL
      verb = core.each_index.find { |i| core[i].end_with?('ing') && i.positive? && i < core.size - 1 && doer?(core[i - 1]) }
      core = core.reject.with_index { |_, i| i == verb } if verb
      [core - SMALL, place.map { one(_1) }]
    end

    # A word before one in -ing: 'plumber fixing', but 'old printing (press)'.
    def doer?(word) = !(SMALL + LOOSE + COLOURS).include?(one(word))

    # { word => the number of the tag it first stands in }
    def places(about)
      parts = about.to_s.include?(',') ? about.to_s.split(',') : about.to_s.split
      parts.each_with_index.with_object({}) { |(part, i), found| list(part).each { found[_1] ||= i } }
    end

    # The first colour that is said is the one of the thing, mostly.
    def coloured?(said, colours)
      colours.all? do |colour|
        named = said.slice(*COLOURS).min_by(&:last)
        named && [colour, *ALIKE[colour]].include?(named.first)
      end
    end

    def share(words, said) = words.empty? ? 1.0 : words.count { said.key?(_1) } / words.size.to_f

    # 1 — all are said at the beginning.
    def weight(words, said) = words.sum { [1 - (said.fetch(_1, 20) / 20.0), 0].max } / words.size

    def split(text)
      text.to_s.downcase.gsub(/(?<=\p{L})['’]s\b/, '').gsub(/black[- ]and[- ]white/, 'monochrome').scan(/[[:alnum:]]+/)
    end

    def list(text) = split(text).map { one(_1) }
    def stems(text) = list(text).to_set

    # One of many, and one word for those that mean the same.
    def one(word) = SAME_AS[word] || singular(word).then { SAME_AS.fetch(_1, _1) }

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
