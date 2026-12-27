# frozen_string_literal: true

module PhotoFinder
  module Banks
    # The key goes in the address, so no address is told in a log or an error.
    class Pixabay < Bank
      # the longer side of the file it gives, whatever it tells of the original
      SIDE = 1280
      # the most it gives for one request
      MOST = 200
      about title: 'Pixabay', env: %w[PIXABAY_API_KEY], licence: 'Pixabay',
            terms_url: 'https://pixabay.com/service/license-summary/',
            base_url: 'https://pixabay.com/api', register_url: 'https://pixabay.com/accounts/register/',
            key_url: 'https://pixabay.com/api/docs/', limits: [[100, 60]]

      def found(words, task)
        orientation = { 'wide' => 'horizontal', 'tall' => 'vertical' }.fetch(task.shape, 'all')
        data = json('/',
                    { key: value('PIXABAY_API_KEY'), q: words[0, 100], image_type: 'photo', orientation: orientation,
                      safesearch: true, per_page: MOST })
        data.fetch('hits').map do |one|
          sides = one.values_at('imageWidth', 'imageHeight')
          part = [SIDE / sides.max.to_f, 1].min
          photo(url: one['largeImageURL'], thumb: one['webformatURL']&.sub(/_640(?=\.\w+\z)/, '_340'),
                width: (sides[0] * part).round, height: (sides[1] * part).round, author: one['user'],
                licence: 'pixabay', page: one['pageURL'], about: text(one['tags'], slug(one['pageURL'])))
        end
      end

      private

      # The words its author gave stand in the address of the page.
      def slug(url) = url.to_s[%r{/([^/]+?)(-\d+)?/?\z}, 1].to_s.tr('-', ' ')
    end

    register Pixabay
  end
end
