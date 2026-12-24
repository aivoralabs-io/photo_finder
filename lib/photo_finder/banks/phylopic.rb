# frozen_string_literal: true

module PhotoFinder
  module Banks
    # Black shapes of animals and plants, only when a silhouette is asked for. It knows them by the scientific name.
    class Phylopic < Bank
      about title: 'PhyloPic', good_for: %i[silhouette], credit: :by_licence, licence: 'the licence of each picture',
            terms_url: 'https://www.phylopic.org/articles/image-usage', base_url: 'https://api.phylopic.org'

      def found(words, _task)
        name = (words.downcase.split - %w[silhouette silhouettes of a the]).join(' ')
        build = json('/images', { filter_name: name }).fetch('build')
        data = json('/images', { filter_name: name, build: build, page: 0, embed_items: true, filter_license_nc: false })
        data.dig('_embedded', 'items').to_a.filter_map do |one|
          links = one['_links']
          file = Array(links['rasterFiles']).first or next
          width, height = file['sizes'].split('x').map(&:to_i)
          photo(url: file['href'], thumb: Array(links['thumbnailFiles']).first&.fetch('href'), width: width, height: height,
                author: one['attribution'], licence: licence_by(links.dig('license', 'href')),
                page: "https://www.phylopic.org/images/#{one['uuid']}", about: "silhouette #{name} #{links.dig('self', 'title')}")
        end
      end
    end

    register Phylopic
  end
end
