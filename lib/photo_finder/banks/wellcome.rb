# frozen_string_literal: true

module PhotoFinder
  module Banks
    class Wellcome < Bank
      LICENCES = { 'pdm' => 'pdm', 'cc-0' => 'cc0', 'cc-by' => 'cc-by 4.0' }.freeze
      about title: 'Wellcome Collection', good_for: %i[history], credit: :by_licence, licence: 'the licence of each picture',
            terms_url: 'https://developers.wellcomecollection.org/', base_url: 'https://api.wellcomecollection.org/catalogue/v2'

      def found(words, task)
        data = json('/images', { query: words, 'locations.license': task.credit? ? 'pdm,cc-0,cc-by' : 'pdm,cc-0', pageSize: 10 })
        data.fetch('results').filter_map do |one|
          place = Array(one['locations']).find { _1.dig('locationType', 'id') == 'iiif-image' } or next
          address = "#{place['url'].to_s.delete_suffix('/info.json')}/full"
          photo(url: "#{address}/2000,/0/default.jpg", thumb: "#{address}/400,/0/default.jpg", author: place['credit'],
                licence: LICENCES[place.dig('license', 'id')],
                page: "https://wellcomecollection.org/works/#{one.dig('source', 'id')}/images?id=#{one['id']}",
                about: one.dig('source', 'title'))
        end
      end
    end

    register Wellcome
  end
end
