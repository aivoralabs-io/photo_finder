# frozen_string_literal: true

module PhotoFinder
  module Banks
    class Cleveland < Bank
      about title: 'Cleveland Museum of Art', good_for: %i[art history], licence: 'CC0',
            terms_url: 'https://www.clevelandart.org/open-access',
            base_url: 'https://openaccess-api.clevelandart.org/api'

      def found(words, _task)
        json('/artworks/', { q: words, cc0: 1, has_image: 1, limit: 30 }).fetch('data').filter_map do |one|
          image = one.dig('images', 'print') || one.dig('images', 'web') or next
          next unless one['share_license_status'] == 'CC0'

          photo(url: image['url'], thumb: one.dig('images', 'web', 'url'), width: image['width'].to_i,
                height: image['height'].to_i, licence: 'cc0', page: one['url'],
                author: Array(one['creators']).first.to_h['description'],
                about: text(one.values_at('title', 'tombstone', 'type', 'technique')))
        end
      end
    end

    register Cleveland
  end
end
