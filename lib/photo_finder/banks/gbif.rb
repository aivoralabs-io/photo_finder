# frozen_string_literal: true

module PhotoFinder
  module Banks
    # The licence of the photo is its own, apart from the one of the record: a photo that does not tell it is left.
    class Gbif < Bank
      about title: 'GBIF', good_for: %i[nature], credit: :by_licence, licence: 'the licence of each photo',
            terms_url: 'https://www.gbif.org/terms',
            base_url: 'https://api.gbif.org/v1'

      def found(words, task)
        data = json('/occurrence/search', { q: words, mediaType: 'StillImage', basisOfRecord: 'HUMAN_OBSERVATION', limit: 50 })
        data.fetch('results').flat_map do |one|
          Array(one['media']).filter_map do |media|
            licence = licence_by(media['license'])
            next unless media['identifier'] && licence.match?(task.credit? ? /\A(cc0|pdm|cc-by)/ : /\A(cc0|pdm)\z/)

            photo(url: https(media['identifier']), author: media['creator'] || media['rightsHolder'], licence: licence,
                  page: "https://www.gbif.org/occurrence/#{one['key']}",
                  about: text(one.values_at('species', 'vernacularName', 'genus'), media['title']),
                  place: text(one.values_at('locality', 'stateProvince', 'country')))
          end
        end
      end
    end

    register Gbif
  end
end
