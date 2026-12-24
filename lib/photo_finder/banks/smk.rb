# frozen_string_literal: true

module PhotoFinder
  module Banks
    class Smk < Bank
      about title: 'SMK, National Gallery of Denmark', good_for: %i[art history], licence: 'public domain',
            terms_url: 'https://www.smk.dk/en/article/smk-open/', base_url: 'https://api.smk.dk/api/v1'

      def found(words, _task)
        data = json('/art/search/', { keys: words, filters: '[has_image:true],[public_domain:true]', offset: 0, rows: 30 })
        data.fetch('items').filter_map do |one|
          next unless one['public_domain'] && one['image_iiif_id']

          photo(url: "#{one['image_iiif_id']}/full/!2000,/0/default.jpg", thumb: one['image_thumbnail'],
                width: one['image_width'], height: one['image_height'],
                author: Array(one['artist']).first, licence: licence_by(one['rights']), page: one['frontend_url'],
                about: Array(one['titles']).map { _1['title'] }.join(' '))
        end
      end
    end

    register Smk
  end
end
