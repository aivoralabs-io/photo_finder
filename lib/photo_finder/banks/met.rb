# frozen_string_literal: true

module PhotoFinder
  module Banks
    # Its search gives numbers of the objects only: the first few are asked for one by one.
    class Met < Bank
      OBJECTS = 6
      about title: 'The Metropolitan Museum of Art', good_for: %i[art history], licence: 'CC0',
            terms_url: 'https://www.metmuseum.org/policies/image-resources',
            base_url: 'https://collectionapi.metmuseum.org/public/collection',
            limits: [[600, 60]]

      def found(words, _task)
        numbers = json('/v1.1/search', { q: words, hasImages: true })['objectIDs'].to_a.first(OBJECTS)
        numbers.filter_map do |number|
          one = json("/v1/objects/#{number}")
          next if !one['isPublicDomain'] || one['primaryImage'].to_s.empty?

          photo(url: one['primaryImage'], thumb: one['primaryImageSmall'], author: one['artistDisplayName'], licence: 'cc0',
                page: one['objectURL'],
                about: text(one.values_at('title', 'objectName', 'medium'), Array(one['tags']).map { _1['term'] }))
        end
      end
    end

    register Met
  end
end
