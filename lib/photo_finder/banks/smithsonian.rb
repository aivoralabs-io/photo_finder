# frozen_string_literal: true

module PhotoFinder
  module Banks
    # The key is of api.data.gov.
    class Smithsonian < Bank
      about title: 'Smithsonian Open Access', good_for: %i[art history nature space], env: %w[SMITHSONIAN_API_KEY],
            licence: 'CC0',
            terms_url: 'https://www.si.edu/openaccess/faq', base_url: 'https://api.si.edu/openaccess/api/v1.0',
            register_url: 'https://api.data.gov/signup/', key_url: 'https://api.data.gov/signup/', limits: [[1000, 3600]]

      def found(words, _task)
        query = { q: %(#{words} AND online_media_type:"Images" AND media_usage:CC0), rows: 30 }
        rows = json('/search', query, headers: { 'X-Api-Key' => value('SMITHSONIAN_API_KEY') }).dig('response', 'rows')
        Array(rows).filter_map do |row|
          told = row.dig('content', 'descriptiveNonRepeating').to_h
          media = Array(told.dig('online_media', 'media')).find do
            _1['type'] == 'Images' && _1.dig('usage', 'access') == 'CC0'
          end or next
          file = Array(media['resources']).find { _1['label'] == 'High-resolution JPEG' } || media
          address = "https://ids.si.edu/ids/deliveryService?id=#{media['idsId']}"
          photo(url: "#{address}&max=2000", thumb: "#{address}&max=400", width: file['width'], height: file['height'],
                author: told['data_source'], licence: 'cc0', page: told['record_link'] || media['guid'],
                about: text(row['title'], media['altTextAccessibility'], row.dig('content', 'indexedStructured', 'topic')),
                place: text(row.dig('content', 'indexedStructured', 'place')))
        end
      end
    end

    register Smithsonian
  end
end
