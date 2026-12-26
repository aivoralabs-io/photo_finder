# frozen_string_literal: true

module PhotoFinder
  # The part of Finder for a task with a country: what the source of a photo names, its words and the place of shooting, says
  # where it is of. Nobody is judged by the face, the skin or the clothes: the picture is not looked at for that.
  #
  # Photos whose source names the country come first, asked with its name; one whose source names another country does not
  # come; one that names none may come after all of these, and is never sure.
  module AtHome
    NOWHERE = 'no country is named'

    private

    # The search with the name of the country, and what there is without a search; all that was found.
    def at_home(spares, &)
      here, others = spares.partition { @country.nil? || here?(_1) }
      [here, library].each { yield _1, _1 }
      return [] unless @country

      @at_home = true
      found = asked(@country, &)
      @at_home = false
      yield others, others if others.any?
      found
    end

    # The countries the source of a photo names, but those the task itself has in its words: French fries are of anywhere.
    # { country => the words that name it }
    def countries(photo)
      (@countries ||= {})[photo.name] ||= begin
        known = Countries.current
        @own_words ||= known.named([*@task.phrases, *@task.context].join(', ')) - [@country]
        # where it was taken is surer than what is said of it
        told_of(photo, known) || known.words(photo.about).except(*@own_words)
      end
    end

    # The country a source told by itself, by the words it gives for it, and the place; nil — neither names one.
    def told_of(photo, known)
      country = known.key(photo.country) || known.named(photo.country).first if photo.country
      told = known.words(photo.place).except(*@own_words)
      told = { country => photo.country_by.to_a.any? ? photo.country_by : [photo.country] }.merge(told) if country
      told if told.any?
    end

    def here?(photo) = !@country.nil? && countries(photo).key?(@country)

    # Another country is named, and not that of the task.
    def abroad?(photo)
      return false if @country.nil?

      others = countries(photo).keys
      count!(NOWHERE, photo) if others.empty?
      return false if others.empty? || others.include?(@country)

      count!('another country is named', photo)
      (@elsewhere ||= []).concat(others)
      true
    end

    # Whether nothing is in doubt but what the sight says.
    def settled?(photo) = @country.nil? || countries(photo).keys == [@country]

    def doubt(photo)
      others = @country ? countries(photo).keys - [@country] : []
      [photo.doubt, (NOWHERE if @country && !here?(photo)), ("named too: #{others.join(', ')}" if others.any?)]
        .compact.join('; ').then { _1 unless _1.empty? }
    end

    # Why some were turned down, for a gradient.
    def elsewhere = (["the source names another country: #{@elsewhere.uniq.first(5).join(', ')}"] if @elsewhere)
  end
end
