# frozen_string_literal: true

module PhotoFinder
  module Banks
    # WIKIMEDIA_CONTACT, when given, goes into the User-Agent, as its rules ask: an address for them to write to.
    class Wikimedia < Bank
      # one of the widths it keeps
      WIDTH = 1920
      # it asks to wait so long at least when it is overloaded
      PAUSE = 5
      # one request at a time is what it lets a program that is not signed in
      TURN = Mutex.new
      # of a program that does not say how to reach whoever runs it
      UNKNOWN = [[10, 60]].freeze
      about title: 'Wikimedia Commons', optional: { 'WIKIMEDIA_CONTACT' => :email }, credit: :by_licence,
            licence: 'the licence of each file', spare: true,
            terms_url: 'https://commons.wikimedia.org/wiki/Commons:Reusing_content_outside_Wikimedia',
            base_url: 'https://commons.wikimedia.org/w/api.php', limits: [[200, 60]]

      def found(words, _task)
        query = { action: 'query', format: 'json', generator: 'search', gsrnamespace: 6, gsrsearch: "#{words} filetype:bitmap",
                  gsrlimit: 50, prop: 'imageinfo', iiprop: 'url|size|extmetadata', iiurlwidth: WIDTH }
        pages = in_turn { patient(query) }.dig('query', 'pages').to_h.values.sort_by { _1['index'].to_i }
        pages.filter_map { |page| (info = Array(page['imageinfo']).first) && read(page, info) }
      end

      def limits = Http.user_agent(URI(base_url).host).match?(%r{@|https?://}) ? super : UNKNOWN

      private

      # Whoever waited goes on only if it was not told to rest meanwhile.
      def in_turn
        waited = false
        until TURN.try_lock
          raise Busy, "#{key}: another search of it goes on" unless time_for?(1)

          waited = true
          sleep(0.05)
        end
        begin
          awake! if waited
          yield
        ensure
          TURN.unlock
        end
      end

      # Its search is often busy, for any request alike, which it says with the code 200: asked once more.
      def patient(query, tries: 2)
        loop do
          data = json('', query)
          return data unless data['error']

          busy!(data['error']['code'], least: Rests::SLOW) if (tries -= 1).zero? || !time_for?(PAUSE + 1)
          sleep(PAUSE)
        end
      end

      def read(page, info)
        meta = info['extmetadata'].to_h.transform_values { plain(_1['value']) }
        small = info['thumburl']
        file = (small || info['url']).sub(/\?utm_.*\z/, '')
        photo(url: file, thumb: small && file.sub("/#{WIDTH}px-", '/330px-'),
              width: (small && info['thumbwidth']) || info['width'],
              height: (small && info['thumbheight']) || info['height'], author: meta['Artist'], licence: allowed(meta),
              page: info['descriptionurl'], year: year(meta['DateTimeOriginal']),
              about: text(page['title'].to_s.delete_prefix('File:').tr('_', ' '), meta['ImageDescription'], meta['Categories']))
      end

      # A camera whose clock was never set says the first day of 1970 or 1980.
      def year(told) = told.to_s.sub(/\A19[78]0-01-01/, '')[/\b1[4-9]\d\d|\b20\d\d/]&.to_i

      def allowed(meta)
        name = meta['LicenseShortName'].to_s.downcase
        case name
        when /\Acc0/ then 'cc0'
        when /\Acc by(-sa)? (\d\.\d)/ then "cc-by#{Regexp.last_match(1)} #{Regexp.last_match(2)}"
        else name
        end
      end
    end

    register Wikimedia
  end
end
