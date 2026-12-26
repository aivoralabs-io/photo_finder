# frozen_string_literal: true

module PhotoFinder
  # What the sight says of a picture for one task: whether it shows the very thing, only a neighbour of it, or is doubtful, and
  # why. The kind of a thing is seen well, so what makes it this one — rubber, tall, with velcro, grey — is asked for itself:
  # the words of the task must be nearer to the picture than the same words with the opposite.
  class Judge
    # near: how near the picture is to the words, -1 to 1; kind: :shows, :neighbour, :doubtful or :strange, see not_seen;
    # why: what is in doubt
    Verdict = Struct.new(:near, :kind, :why, keyword_init: true)

    # a neighbour counts a little less than the thing
    NEIGHBOUR = 0.01
    # farther than this from the words it is doubtful anyway, whatever else is seen
    FAR = 0.07
    # so much nearer the picture must be to the words of the task than to those with the opposite
    CLEARLY = 0.006
    # and to a person at work, with a thing, than to a person alone
    SETTING = 0.01
    # what a word of the task is compared with, unless the task tells its own (opposites)
    OPPOSITES = {
      'rubber' => %w[leather], 'leather' => %w[canvas], 'suede' => ['shiny leather'], 'felt' => %w[leather],
      'canvas' => %w[leather], 'velcro' => %w[lace-up], 'hook and loop' => %w[lace-up],
      'sheepskin' => %w[plastic gel foam black], 'wool' => %w[plastic],
      'woolen' => %w[plastic], 'fur' => %w[plastic], 'wooden' => %w[metal], 'metal' => %w[wooden], 'stone' => %w[wooden],
      'glass' => %w[plastic], 'paper' => %w[plastic], 'tall' => %w[short], 'high' => %w[low], 'low' => %w[tall],
      'short' => %w[long], 'long' => %w[short], 'round' => %w[square], 'square' => %w[round], 'open' => %w[closed],
      'closed' => %w[open], 'frozen' => %w[fresh], 'dried' => %w[fresh], 'fresh' => %w[dried], 'sliced' => %w[whole],
      'whole' => %w[sliced], 'striped' => %w[plain], 'knitted' => %w[leather], 'electric' => %w[wooden],
      'folded' => %w[hanging], 'empty' => %w[crowded], 'old' => %w[modern], 'vintage' => %w[modern], 'modern' => %w[old],
      'black' => %w[brown white], 'white' => %w[black grey], 'gray' => %w[blue brown], 'grey' => %w[blue brown],
      'red' => %w[blue brown], 'blue' => %w[red brown], 'green' => %w[red brown], 'yellow' => %w[brown green],
      'orange' => %w[green brown], 'pink' => %w[blue brown], 'purple' => %w[red blue], 'brown' => %w[black grey],
      'beige' => %w[black brown], 'burgundy' => ['bright red', 'black'], 'navy' => %w[brown black]
    }.freeze
    # of a person
    AGES = { 'young' => %w[old], 'old' => %w[young], 'older' => %w[young], 'elderly' => %w[young], 'senior' => %w[young],
             'middle aged' => %w[young] }.freeze
    SEXES = { 'woman' => 'a man', 'man' => 'a woman', 'girl' => 'a boy', 'boy' => 'a girl' }.freeze
    # What has a thing with it, and is not made another by it: somebody with a guitar, a room with tables. With anything else it
    # is a part of the thing: a shoe with a strap.
    WHO = (%w[person people man men woman women girl boy child children kid baby couple family crowd portrait selfie face] +
           %w[musician guitarist drummer singer dancer actor artist painter worker builder plumber electrician mechanic welder
              carpenter craftsman potter shoemaker tailor seamstress hairdresser barber chef cook baker waiter barista seller
              farmer gardener beekeeper fisherman hunter driver cyclist runner athlete doctor nurse vet veterinarian teacher
              student pupil reader writer photographer soldier manager courier]).freeze
    WHERE = %w[room kitchen bedroom bathroom hall library cafe restaurant bar shop market workshop garage factory office studio
               classroom school hotel hostel apartment house home cottage cabin hut castle church building theater stage museum
               station corridor lobby staircase balcony terrace attic cellar basement interior yard courtyard garden orchard park
               street road alley square city town village field meadow farm forest beach river lake sea mountain landscape
               view].freeze
    # a part of the world that is not wanted is seen by its streets
    PLACES = %w[asia asian japan japanese china chinese vietnam thailand korea india].freeze
    STREETS = ['an asian street', 'a european street'].freeze

    # So near a picture must be to a word of not_seen. By the eye on 130 photos of Wikimedia: 31 of 49 with banknotes, flags and
    # foreign letters were seen so, and 2 of 81 of streets, houses and rooms.
    STRANGE = 0.04
    # Somebody is seen when the picture is nearer to one of the first than to all of the second. By the eye on 2600 photos: of 270
    # people, most of them at work, 12 were not seen so, of some 2100 pictures without anybody 2 in a hundred were taken for one.
    PEOPLE = ['a person', 'a portrait of a person', 'people', 'a man', 'a woman', 'a child', 'a person at work',
              'a person working with their hands', 'a man repairing something', 'a person cooking food', 'a worker in an apron',
              'a group of people', 'a crowd', 'a seller at a market', 'a person far away'].freeze
    NOBODY = ['an empty room', 'a landscape', 'a machine', 'a building', 'an animal', 'food on a table',
              'an object without people', 'a car', 'a product on a white background', 'fruit', 'a printed page',
              'a pair of shoes', 'tools', 'a frying pan', 'a desk with things on it', 'an insect'].freeze
    # so much farther nobody is there for sure, 3 of those 270 were; between the two it is a doubt
    EMPTY = 0.02

    def initialize(eyes, task, old: false)
      @eyes = eyes
      @task = task
      @old = old
    end

    # Whether the task asks for what only a look can tell: must_show, not_seen.
    def strict? = !@task.must_show.nil? || @task.not_seen['strange'].any?

    # Somebody must be on it. Error — nobody is; words — it is not sure; nil — somebody is.
    def somebody!(vector)
      return if @task.must_show.nil?

      nearer = nearest(vector, PEOPLE).first - nearest(vector, NOBODY).first
      raise Error, 'nobody is seen on it' if nearer <= -EMPTY

      'it is not sure that somebody is on it' if nearer <= 0
    end

    # What of not_seen the picture seems to show, in words; nil — nothing. Only a doubt: signs and flags are seen less surely
    # than people are.
    def strange(vector)
      there, what = nearest(vector, @task.not_seen['strange'])
      return if there.nil? || there < STRANGE

      here, = nearest(vector, @task.not_seen['own'])
      "seems to show: #{what}" if here.nil? || there > here
    end

    # Of the vector of a picture; Error — it shows something else.
    def call(vector)
      nobody = somebody!(vector)
      see = near(vector, @task.see)
      neighbour, beside = @task.neighbours.map { [near(vector, _1) - NEIGHBOUR, _1] }.max_by(&:first)
      best = [see, neighbour].compact.max
      raise Error, 'the sight sees something else' if best < Sight::OTHER || other?(vector, best)

      strange = strange(vector)
      return verdict(best, :strange, strange) if strange
      return verdict(best, :doubtful, nobody) if nobody

      missing = missing(vector, @task.see) || setting(vector, see) if see >= FAR
      return verdict(see, :shows) if see >= Sight::SHOWS && missing.nil?
      if neighbour && neighbour >= Sight::SHOWS && missing(vector, beside).nil?
        return verdict(best, :neighbour, "a neighbour: #{beside}#{", not #{missing}" if missing}")
      end

      verdict(best, :doubtful, missing ? "not seen: #{missing}" : 'the picture is not near enough to the words')
    end

    private

    def verdict(near, kind, why = nil) = Verdict.new(near: near.round(3), kind: kind, why: why)

    def near(vector, text) = Sight.near(vector, @eyes.words(text))

    # [how near the nearest of the words is, which they are]
    def nearest(vector, words) = words.map { [near(vector, _1), _1] }.max_by(&:first).to_a

    # It is a drawing, what must not be there, or a man instead of a woman.
    def other?(vector, best)
      drawn = @old ? [] : Sight::DRAWN
      return true if drawn.any? { near(vector, _1) > best }
      return true if unwanted.any? { |words| near(vector, words) >= [best, Sight::SHOWS].min }
      return true if abroad?(vector)

      sex = person or return false
      near(vector, SEXES[sex]) > near(vector, "a #{sex}")
    end

    # A people is looked for in the words of the source only, nobody is judged by looks.
    def unwanted = @unwanted ||= @task.unwanted.reject { Countries.current.people?(_1) }

    def abroad?(vector)
      return false unless @task.unwanted.any? { |words| PLACES.include?(words.downcase) }

      there, here = STREETS.map { near(vector, _1) }
      there > here && there > Sight::OTHER
    end

    # The one person the task is about: 'woman', 'man'…
    def person
      @person ||= [Words.split(@task.see).map { Words.one(_1) }.uniq & SEXES.keys].map { _1.one? ? _1.first : false }.first
    end

    # The first word that makes the thing what it is and is not seen; nil — all are.
    def missing(vector, words)
      own = nil
      pairs(words).each do |word, others|
        own ||= near(vector, words)
        return word if others.any? { near(vector, _1) > own - CLEARLY }
      end
      nil
    end

    # 'in a workshop' of 'man in a workshop', when it is only a man.
    def setting(vector, see)
      return unless person

      alone, place = @task.see.match(/\A(.+?)\s((?:in|on|with|at|near|behind)\s.+)\z/i)&.captures
      place if alone && see - near(vector, alone) < SETTING
    end

    # { 'rubber' => ['yellow leather boots'] } of 'yellow rubber boots'; what stands after on, in, at is not of the thing, what
    # stands after with is, but not of a person or a place.
    def pairs(words)
      @pairs ||= {}
      @pairs[words] ||= begin
        ends = Words::PLACES - (thing?(words) ? %w[with] : [])
        thing = words[/\A.+?(?=\s(?:#{ends.join('|')})\s|\z)/i]
        known = OPPOSITES.merge(person ? { 'vintage' => [], 'modern' => [], **AGES } : {}, @task.opposites)
        known.filter_map do |word, others|
          at = /\b#{word.split.map { Regexp.escape(_1) }.join('[\s-]')}\b/i
          next if others.empty? || !thing.match?(at)

          [word, others.map { |other| words.sub(at) { other } }]
        end.to_h
      end
    end

    # Neither a person nor a place: 'womens shoes' are a thing, a 'woman portrait' is not.
    def thing?(words)
      said = words.downcase.split(/\swith\s/).first.gsub(/\b\w+['’]s?(?=\s)/, '').scan(/[[:alnum:]]+/)
      !said.intersect?(WHO) && !(WHO + WHERE).include?(Words.asked(words).must.first)
    end
  end
end
