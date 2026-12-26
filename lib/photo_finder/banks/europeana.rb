# frozen_string_literal: true

module PhotoFinder
  module Banks
    # Each item has its own rights.
    class Europeana < Bank
      about title: 'Europeana', good_for: %i[art history], env: %w[EUROPEANA_API_KEY], credit: :by_licence,
            licence: 'the rights of each item',
            terms_url: 'https://www.europeana.eu/en/rights/terms-of-use', base_url: 'https://api.europeana.eu/record/v2',
            register_url: 'https://www.europeana.eu/account/api-keys', key_url: 'https://www.europeana.eu/account/api-keys'

      def found(words, task)
        rights = %w[*/publicdomain/mark/* */publicdomain/zero/*] + (task.credit? ? %w[*/licenses/by/* */licenses/by-sa/*] : [])
        query = [[:wskey, value('EUROPEANA_API_KEY')], [:query, words], [:media, true], [:qf, 'TYPE:IMAGE'],
                 [:qf, "RIGHTS:(#{rights.join(' OR ')})"], [:profile, 'rich'], [:rows, 20]]
        json('/search.json', query).fetch('items').filter_map do |one|
          url = Array(one['edmIsShownBy']).first or next
          author = Array(one['dcCreatorLangAware'].to_h['en'] || one['dcCreator']).first || Array(one['dataProvider']).first
          photo(url: https(url), thumb: Array(one['edmPreview']).first, author: author,
                licence: licence_by(Array(one['rights']).first), page: "https://www.europeana.eu/item#{one['id']}",
                about: text(one['title'], one.dig('dcTitleLangAware', 'en'), one.dig('edmConceptPrefLabelLangAware', 'en')),
                place: text(one['edmPlaceLabelLangAware'].to_h.values.flatten.uniq))
        end
      end
    end

    register Europeana
  end
end
