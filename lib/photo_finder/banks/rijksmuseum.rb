# frozen_string_literal: true

module PhotoFinder
  module Banks
    # Its search gives addresses of the objects; the picture of one is two more steps away (Linked Art).
    class Rijksmuseum < Bank
      OBJECTS = 3
      about title: 'Rijksmuseum', good_for: %i[art history], licence: 'public domain, CC0',
            terms_url: 'https://data.rijksmuseum.nl/policy/',
            base_url: 'https://data.rijksmuseum.nl', limits: [[120, 60]]

      def found(words, _task)
        data = json('/search/collection', { title: words, imageAvailable: true })
        data['orderedItems'].to_a.first(OBJECTS).filter_map { work(_1['id']) }
      end

      private

      def work(id)
        object = record(id)
        shown = record(object.dig('shows', 0, 'id') || return)
        file = record(shown.dig('digitally_shown_by', 0, 'id') || return).dig('access_point', 0, 'id') or return
        size = json("#{file[%r{\A.*?micr\.io/[^/]+}] || return}/info.json")
        photo(url: file.sub('/full/max/', '/full/!2000,2000/'), thumb: file.sub('/full/max/', '/full/!400,400/'),
              width: size['width'], height: size['height'], author: painter(object),
              licence: allowed(shown), page: id, about: names(object).join(' '))
      end

      def record(id) = json(id.sub('https://id.', 'https://data.'), headers: { 'Accept' => 'application/ld+json' })

      def names(object) = Array(object['identified_by']).select { _1['type'] == 'Name' }.flat_map { Array(_1['content']) }

      def allowed(shown)
        rights = Array(shown['subject_to']).flat_map { Array(_1['classified_as']) }
        licence_by(rights.map { _1['id'].to_s }.find { _1.include?('creativecommons') })
      end

      def painter(object)
        told = Array(object.dig('produced_by', 'part')).flat_map { Array(_1['referred_to_by']) }.flat_map { Array(_1['content']) }
        told.find { _1.to_s.include?(': ') }.to_s[/: (.*?)( \(|\z)/, 1]
      end
    end

    register Rijksmuseum
  end
end
