# frozen_string_literal: true

module PhotoFinder
  # What the sight says of a picture for one task: whether it shows the very thing, only a neighbour of it, or is doubtful, and
  # why. The kind of a thing is seen well, so what makes it this one — rubber, tall, with velcro, grey — is asked for itself:
  # the words of the task must be nearer to the picture than the same words with the opposite.
  class Judge
    # near: how near the picture is to the words, -1 to 1; kind: :shows, :neighbour or :doubtful; why: what is in doubt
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
      'canvas' => %w[leather], 'velcro' => %w[lace-up], 'sheepskin' => %w[plastic gel foam black], 'wool' => %w[plastic],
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
    # a part of the world that is not wanted is seen by its streets
    PLACES = %w[asia asian japan japanese china chinese vietnam thailand korea india].freeze
    STREETS = ['an asian street', 'a european street'].freeze

    def initialize(eyes, task, old: false)
      @eyes = eyes
      @task = task
      @old = old
    end

    # Of the vector of a picture; Error — it shows something else.
    def call(vector)
      see = near(vector, @task.see)
      neighbour, beside = @task.neighbours.map { [near(vector, _1) - NEIGHBOUR, _1] }.max_by(&:first)
      best = [see, neighbour].compact.max
      raise Error, 'the sight sees something else' if best < Sight::OTHER || other?(vector, best)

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

    # It is a drawing, what must not be there, or a man instead of a woman.
    def other?(vector, best)
      drawn = @old ? [] : Sight::DRAWN
      return true if drawn.any? { near(vector, _1) > best }
      return true if @task.unwanted.any? { |words| near(vector, words) >= [best, Sight::SHOWS].min }
      return true if abroad?(vector)

      sex = person or return false
      near(vector, SEXES[sex]) > near(vector, "a #{sex}")
    end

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

    # { 'rubber' => ['yellow leather boots'] } of 'yellow rubber boots'; what stands after on, in, at is not of the thing.
    def pairs(words)
      @pairs ||= {}
      @pairs[words] ||= begin
        thing = words[/\A.+?(?=\s(?:#{Words::PLACES.join('|')})\s|\z)/i]
        known = OPPOSITES.merge(person ? { 'vintage' => [], 'modern' => [], **AGES } : {}, @task.opposites)
        known.filter_map do |word, others|
          at = /\b#{Regexp.escape(word)}\b/i
          next if others.empty? || !thing.match?(at)

          [word, others.map { |other| words.sub(at) { other } }]
        end.to_h
      end
    end
  end
end
