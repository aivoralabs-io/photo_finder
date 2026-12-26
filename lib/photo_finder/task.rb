# frozen_string_literal: true

module PhotoFinder
  # What to find. Only see is needed.
  #
  #   see: cup of coffee              # what must be seen, in English
  #   not: [jug, teapot]              # what must not be there
  #   neighbours: [espresso cup]      # what may stand for it, in this order, when it is not found
  #   context: [footwear, shop]       # of these one at least must be named: the word of the thing has other meanings
  #   shape: wide                     # wide | tall | square | any
  #   min_width: 1200
  #   min_height: 600
  #   avoid: ['https://…']            # the pages of the photos used already or refused
  #   kind: photo                     # or the subject that calls the banks of it: art | history | nature | space | silhouette
  #   credit: false                   # true — photos whose author must be named are let in
  #   colours: ['#7a5c3e']            # for the gradient, when nothing is found
  #   opposites: { velcro: laces }    # with the sight: what must not be seen instead of a word of see; the usual ones are known
  #   country: ukraine               # photos whose source names it come first, those that name another one do not come
  #   must_show: person              # somebody must be seen on the picture
  #   not_said: [soldier]            # words the source may not have; the picture is not asked, as it is for not
  #   not_seen: { strange: [an american flag], own: [a room] }  # with the sight: nearer to one of strange than to all of own —
  #                                  # taken last and never sure
  #   convert: webp                   # the photo is converted too: webp, or { to: webp, width: 1600, quality: 82 }, see Convert
  class Task
    KEYS = %w[ident see not neighbours context shape min_width min_height avoid kind credit colours opposites
              country must_show not_said not_seen convert].freeze
    KINDS = %w[photo art history nature space silhouette].freeze
    # the least size of each shape
    SHAPES = { 'wide' => [1200, 600], 'tall' => [700, 900], 'square' => [800, 800], 'any' => [800, 600] }.freeze
    # the sides of the gradient
    DRAWN = { 'wide' => 3 / 2r, 'tall' => 3 / 4r, 'square' => 1r, 'any' => 3 / 2r }.freeze
    LARGEST = 10_000
    MUST_SHOW = %w[person].freeze
    NOT_SEEN = %w[strange own].freeze
    IDENT = %r{\A[[:alnum:]_][[:alnum:]_.-]*(/[[:alnum:]_][[:alnum:]_.-]*)*\z}

    # A Hash, a Task or the path of a YAML file, whose name is the ident unless it tells another. ident: this one and no other.
    def self.read(from, ident: nil)
      return from if from.is_a?(Task)
      return new(from) if from.is_a?(Hash)

      told = YAML.safe_load_file(from.to_s)
      raise TaskError, "#{from}: not a task" unless told.is_a?(Hash)

      named = ident ? told.merge('ident' => ident) : { 'ident' => File.basename(from.to_s, '.*') }.merge(told)
      new(named)
    rescue SystemCallError, Psych::Exception => e
      raise TaskError, "#{from}: #{e.class}"
    end

    attr_reader :ident, :see, :neighbours, :context, :avoid, :shape, :min_width, :min_height, :kind, :colours, :opposites,
                :convert, :country, :must_show, :not_said, :not_seen

    def initialize(told)
      told = told.transform_keys(&:to_s)
      unknown = told.keys - KEYS
      raise TaskError, "unknown in the task: #{unknown.join(', ')}. Known: #{KEYS.join(', ')}" if unknown.any?

      @told = told.compact
      @see = told['see'].to_s.strip
      @not, @neighbours, @context, @avoid, @colours, @not_said =
        told.values_at('not', 'neighbours', 'context', 'avoid', 'colours', 'not_said').map { list(_1) }
      @shape = (told['shape'] || 'wide').to_s
      @kind = (told['kind'] || 'photo').to_s
      @credit = told['credit'] == true
      @opposites = opposites!(told['opposites'])
      @not_seen = not_seen!(told['not_seen'])
      @must_show = told['must_show']&.to_s
      @country = country!(told['country'])
      @convert = Convert.told(told['convert'])
      @ident = (told['ident'] || see.downcase.gsub(/[^a-z0-9]+/, '-').gsub(/\A-|-\z/, '')[0, 80]).to_s
      check!
      sizes!(told)
    end

    # What it was made of, to be written and read again.
    def to_h = @told.merge('ident' => ident)

    # The same, without these photos too.
    def without(pages) = Task.new(to_h.merge('avoid' => (avoid + pages.compact).uniq))

    def unwanted = @not

    # Whether somebody is to be on it: true, false — nobody; nil — it is all the same.
    def person
      return true if must_show == 'person'

      false if (@not + @not_said).any? { %w[person persons people human].include?(_1.downcase) }
    end

    def credit? = @credit
    def phrases = [see, *neighbours]

    # The colours of the thing, by its words.
    def named_colours = @named_colours ||= Words.asked(see).colours

    def shaped?(width, height)
      case shape
      when 'wide' then width >= height * 1.3
      when 'tall' then height >= width * 1.15
      when 'square' then (width / height.to_f).between?(0.8, 1.25)
      else true
      end
    end

    # The size of the gradient.
    def drawn = [min_width, [(min_width / DRAWN[shape]).round, min_height].max]

    private

    def list(value) = Array(value).map { _1.to_s.strip }.reject(&:empty?)

    def opposites!(value)
      raise TaskError, 'opposites: a word of see and what is not to be seen instead' unless value.nil? || value.is_a?(Hash)

      value.to_h.to_h { |word, others| [word.to_s, list(others)] }
    end

    # A list alone is what is strange.
    def not_seen!(value)
      value = { 'strange' => value } unless value.is_a?(Hash)
      value = value.transform_keys(&:to_s)
      unknown = value.keys - NOT_SEEN
      raise TaskError, "not_seen: #{NOT_SEEN.join(' and ')}, not #{unknown.join(', ')}" if unknown.any?

      lists = NOT_SEEN.to_h { [_1, list(value[_1])] }
      people = lists.values.flatten.find { Countries.current.people?(_1) }
      raise TaskError, "not_seen: nobody is judged by looks, put it into not_said: #{people}" if people

      lists
    end

    def country!(value)
      return if value.to_s.strip.empty?

      Countries.current.key(value) || raise(TaskError, "no country #{value}: name it in config.countries")
    end

    def check!
      raise TaskError, 'the task does not say what must be seen (see)' if see.empty?
      raise TaskError, "no shape #{shape}: #{SHAPES.keys.join(', ')}" unless SHAPES.key?(shape)
      raise TaskError, "no kind #{kind}: #{KINDS.join(', ')}" unless KINDS.include?(kind)
      raise TaskError, "must_show: #{MUST_SHOW.join(', ')}" unless must_show.nil? || MUST_SHOW.include?(must_show)
      raise TaskError, "not a name of a file: #{ident.inspect}" unless ident.match?(IDENT)
    end

    def sizes!(told)
      width, height = told.values_at('min_width', 'min_height')
      wrong = [width, height].compact.reject { _1.is_a?(Integer) && _1.between?(1, LARGEST) }
      raise TaskError, "not a size: #{wrong.join(', ')}" if wrong.any?

      usual = SHAPES[shape]
      # one side given: the other follows by the shape
      @min_width = width || (height ? [(height * usual[0] / usual[1].to_f).round, 1].max : usual[0])
      @min_height = height || (width ? [(width * usual[1] / usual[0].to_f).round, 1].max : usual[1])
    end
  end
end
