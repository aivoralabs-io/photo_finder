# frozen_string_literal: true

module PhotoFinder
  module Banks
    # Many open collections by one search. The key is an application registered there; a token of it is good for some hours.
    class Openverse < Bank
      about title: 'Openverse', env: %w[OPENVERSE_CLIENT_ID OPENVERSE_CLIENT_SECRET], credit: :by_licence,
            licence: 'the licence of each work', terms_url: 'https://docs.openverse.org/terms_of_service.html',
            base_url: 'https://api.openverse.org/v1', register_url: 'https://api.openverse.org/v1/#tag/auth',
            key_url: 'https://api.openverse.org/v1/#tag/auth', limits: [[100, 60], [10_000, 86_400]]
      TOKENS = Mutex.new
      FREE = %w[cc0 pdm].freeze

      def found(words, task)
        query = { q: words, license: task.credit? ? 'cc0,pdm,by,by-sa' : 'cc0,pdm', category: 'photograph', size: 'large',
                  page_size: 20 }
        query[:aspect_ratio] = task.shape unless task.shape == 'any'
        searched(query).fetch('results').map do |one|
          licence = one['license'].to_s
          licence = "cc-#{licence} #{one['license_version']}".strip unless FREE.include?(licence)
          photo(url: https(one['url']), thumb: one['thumbnail'], width: one['width'], height: one['height'],
                author: one['creator'], licence: licence,
                page: one['foreign_landing_url'], about: text(one['title'], Array(one['tags']).map { _1['name'] }))
        end
      end

      def registers? = true

      # An application is registered by one request; until the link in its letter is opened the limits are small.
      def register(email)
        told = { name: "photo_finder-#{SecureRandom.hex(6)}", description: 'Finds openly licensed photos', email: email }
        data = json('/auth_tokens/register/', body: told)
        pair = data.values_at('client_id', 'client_secret')
        env.zip(pair).to_h if pair.all?
      rescue Error, JSON::ParserError
        nil
      end

      private

      # A token may end before its time: another one is asked for, once.
      def searched(query)
        given = token
        json('/images/', query, headers: bearer(given), token: true)
      rescue TokenOver
        TOKENS.synchronize { @token = nil if @token && @token[:value] == given }
        json('/images/', query, headers: bearer(token))
      end

      def bearer(token) = { 'Authorization' => "Bearer #{token}" }

      # The one there is, while it is good and the key is the same.
      def token
        TOKENS.synchronize do
          pair = env.map { value(_1) }
          return @token[:value] if @token && @token[:pair] == pair.hash && @token[:till] > Time.now

          form = { grant_type: 'client_credentials', client_id: pair[0], client_secret: pair[1] }
          data = json('/auth_tokens/token/', form: form)
          @token = { value: data.fetch('access_token'), till: Time.now + data['expires_in'].to_i - 60, pair: pair.hash }
          @token[:value]
        end
      end
    end

    register Openverse
  end
end
