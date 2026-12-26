# frozen_string_literal: true

module PhotoFinder
  module Banks
    # NASA is named as the source; nothing may look like its approval.
    class Nasa < Bank
      about title: 'NASA Image and Video Library', good_for: %i[space], credit: :always, licence: 'NASA',
            terms_url: 'https://www.nasa.gov/nasa-brand-center/images-and-media/', base_url: 'https://images-api.nasa.gov'

      def found(words, _task)
        items = json('/search', { q: words, media_type: 'image', page_size: 30 }).dig('collection', 'items')
        Array(items).filter_map do |one|
          told = Array(one['data']).first.to_h
          file = Array(one['links']).select { _1['width'].to_i.between?(1, 4000) }.max_by { _1['width'].to_i } or next
          small = Array(one['links']).select { _1['width'].to_i.positive? }.min_by { _1['width'].to_i }
          photo(url: https(file['href']), thumb: https(small['href']), width: file['width'], height: file['height'],
                author: told['photographer'] || 'NASA', licence: 'nasa',
                credit: 'NASA', page: "https://images.nasa.gov/details/#{told['nasa_id']}",
                about: text(told['title'], told['keywords']), place: told['location'])
        end
      end
    end

    register Nasa
  end
end
