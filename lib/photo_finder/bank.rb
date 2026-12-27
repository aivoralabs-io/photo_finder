# frozen_string_literal: true

require 'cgi'

module PhotoFinder
  # A bank of photos: what is told of it, and the requests to it. An adapter gives found(words, task) — photos made by photo(…),
  # with what the bank says of each and its licence.
  #
  #   class PhotoFinder::Banks::Nasa < PhotoFinder::Bank
  #     about title: 'NASA', good_for: %i[space], base_url: 'https://images-api.nasa.gov', …
  #     def found(words, _task) = json('/search', q: words)['items'].map { photo(…) }
  #   end
  class Bank
    # good_for: common or the subjects of Words
    # env: the names of its keys, all are needed; register_url, key_url: where to get them
    # optional: { name => type } of what may be given too
    # credit: none | by_licence (what the licence of each photo asks) | always
    # limits: [[requests, seconds], …] of the bank; days: how long an answer is kept
    # spare: asked when the others have too few
    # closed: why it is not asked though its terms let us
    ABOUT = { title: nil, good_for: %i[common], env: [], optional: {}, credit: :none, licence: nil, terms_url: nil,
              base_url: nil, register_url: nil, key_url: nil, limits: [[60, 60]], days: 1, spare: false, closed: nil }.freeze
    # The bank says that the request is wrong, or refuses the key.
    class Rejected < Error; end
    class KeyRefused < Busy; end
    # The token given by the bank for the key is good no more, the key may be.
    class TokenOver < Error; end

    # what a key is tried with: every bank has it; and for how long
    TRIAL = 'flower'
    TRIED = 10
    # of those whose size the bank does not tell, how many are looked at, by the first bytes of the file
    MEASURED = 4
    HEAD = 128 * 1024
    # photos of one author one after another are mostly a series
    OF_AUTHOR = 2

    class << self
      def about(**told)
        unknown = told.keys - ABOUT.keys
        raise ArgumentError, "unknown: #{unknown.join(', ')}" if unknown.any?

        @told = ABOUT.merge(told).freeze
      end

      attr_reader :told
    end

    ABOUT.each_key { |name| define_method(name) { self.class.told[name] } }

    def key = self.class.name.split('::').last.downcase.to_sym

    def on? = off.nil?

    # Why it is not asked at all; nil — it is.
    def off
      return 'off' unless PhotoFinder.config.banks.map(&:to_sym).include?(key)
      return "closed: #{closed}" if closed

      'no key' if missing.any?
    end

    def state
      rest = Rests.rest(key)
      state = off || (rest ? "resting until #{till(rest)}, #{rest['why']}" : 'on')
      { key: key, title: title, state: state, needs: env, missing: missing, last: Rests.last(key) }
    end

    # The names of the keys it has not got.
    def missing = env.reject { PhotoFinder.config.key(_1) }

    # Where its key is.
    def url = key_url || register_url

    # What a person may give: [{ name:, type: :key | :email | :text, needed: }]
    def fields
      env.map { { name: _1, type: :key, needed: true } } + optional.map { |name, type| { name: name, type: type, needed: false } }
    end

    # { title:, purpose:, steps: [], fields: { name => title } } in the language.
    def texts(locale) = Texts.bank(self, locale)

    # A small real request: :works | :refused | :no_answer. values: { name => value } to be tried instead of those there are.
    def check(values = nil)
      before = %i[photo_finder_keys photo_finder_till].to_h { [_1, Thread.current[_1]] }
      Thread.current[:photo_finder_keys] = values&.to_h { |name, value| [name.to_s, value.to_s.strip] }
      Thread.current[:photo_finder_till] = PhotoFinder.now + TRIED
      noted { found(TRIAL, Task.new(see: TRIAL)) }
      Rests.forget!(key)
      :works
    rescue KeyRefused, Rejected
      # what was only tried says nothing of the key there is
      Rests.forget!(key) if values
      env.any? ? :refused : :no_answer
    rescue Error
      :no_answer
    ensure
      before.each { |name, value| Thread.current[name] = value }
    end

    # Whether a key can be had by a mail, without a page of the bank; register(email) => { name => value } or nil.
    def registers? = false
    def register(_email) = nil

    # Of the tier it is asked in, see Sources.
    def priority = PhotoFinder.config.sources.priority(key)

    # Seconds it is waited for; nil — as the settings say.
    def within = nil

    # What the bank has for the words, kept as long as it asks. country: only of it, a bank is asked with its name.
    def photos(words, task, country = nil)
      words = [words, country].compact.join(' ')
      known(words, task) || begin
        awake!
        noted { spread(measured(found(words, task))) }.tap do |list|
          Rests.keep(kept_as(words, task), list.map(&:row), days * 86_400)
        end
      end
    end

    # The answer it gave before, without a request; nil — there is none.
    def known(words, task, country = nil)
      Rests.kept(kept_as([words, country].compact.join(' '), task))&.map { Photo.of(_1) }
    end

    # How much of its limits is left, 0 to 1.
    def room = Rests.room(key, limited)

    private

    def kept_as(words, task) = [key, words, task.shape, task.min_width, task.min_height, task.credit?].to_json

    def limited = PhotoFinder.config.limits.fetch(key, limits)

    def value(name) = Thread.current[:photo_finder_keys]&.fetch(name, nil) || PhotoFinder.config.key(name)

    # credit is told only of a photo that needs one.
    def photo(licence:, author: nil, credit: nil, **told)
      licence = licence.to_s.downcase
      credit ||= [author, licence.upcase.sub('CC-', 'CC '), told[:page]].compact.join(', ') if licence.start_with?('cc-by')
      author = author.to_s.strip[0, 200]
      Photo.new(bank: key.to_s, licence: licence, author: author.empty? ? nil : author, credit: credit, **told)
    end

    # What came back, noted for the state of the bank: how many and how fast, or why not.
    def noted
      began = PhotoFinder.now
      list = yield
      Rests.told!(key, "#{list.size} found, #{((PhotoFinder.now - began) * 1000).round} ms")
      list
    rescue Error => e
      Rests.told!(key, e.message)
      raise
    rescue KeyError, TypeError, NoMethodError, ArgumentError, JSON::ParserError => e # an answer of another form than we know
      Rests.told!(key, "not understood (#{e.class})") # its text may name a key
      raise Error, "#{key}: the answer is not understood (#{e.class})"
    end

    # path: after base_url, or a whole address the bank gave.
    # token: true — a token goes with it, TokenOver is raised when it is not taken.
    def json(path, query = {}, headers: {}, form: nil, body: nil, token: false)
      url = path.start_with?('https://') ? path : base_url + path
      url += "?#{URI.encode_www_form(query)}" if query.any?

      take_turn!
      sent = form || body
      response = sent ? Http.request(url, headers: headers, form: form, json: body) : Http.follow(url, headers: headers)
      raise TokenOver, "#{key}: the token is not taken" if token && response.status == 401

      JSON.parse(answered(response))
    rescue *Http::FAILURES => e
      Rests.rest!(key, Rests::SLOW, e.class.name)
      raise Busy, "#{key}: #{e.class}"
    end

    def awake!
      rest = Rests.rest(key) or return
      left = rest['till'] - Time.now.to_i if rest['why'] == '429'
      raise Busy.new("#{key}: rests until #{till(rest)}, #{rest['why']}", wait: left)
    end

    # Whether so many seconds are left to it.
    def time_for?(seconds) = PhotoFinder.now + seconds <= Thread.current[:photo_finder_till].to_f

    def till(rest) = Time.at(rest['till']).utc.strftime('%F %T UTC')

    # Over its limit it is passed by at once: another bank has room.
    def take_turn!
      wait = Rests.full(key, limited)
      raise Busy.new("#{key}: over its limit, room in #{wait} s", wait: wait) if wait

      Banks.count!(key)
    end

    # No address in what is told: the key of some stands in it.
    def answered(response)
      raise Error, "#{key}: the answer is too large" if response.truncated

      case response.status
      when 200..299 then response.body.force_encoding(Encoding::UTF_8).scrub
      when 429, 500..599 then busy!(response.status, response.retry_after)
      when 401, 403
        guarded! if response.headers['cf-mitigated'] == 'challenge'
        # one 403 of a guard before the bank says nothing of the key
        busy!(403, least: Rests::SLOW) if response.status == 403 && Rests.first!(key, 403)

        Rests.rest!(key, Rests::REFUSED, "#{response.status}, refused")
        raise KeyRefused, "#{key}: #{response.status}, refused#{': is its key right?' if env.any?}"
      when 400 then raise Rejected, "#{key}: 400#{': is its key right?' if env.any?}"
      else raise Error, "#{key}: #{response.status}"
      end
    end

    # Cloudflare before the bank asks whoever comes from this address to prove to be a person with a browser: the bank saw neither
    # the request nor the key. A program does not answer that; only the bank can let the address in.
    def guarded!
      Rests.rest!(key, Rests::REFUSED, '403, a guard before the bank lets no program in from this address')
      raise Busy, "#{key}: 403, a guard before the bank (Cloudflare) lets no program in from this address, " \
                  'the key was not looked at'
    end

    def busy!(why, seconds = 0, least: Rests::BUSY)
      seconds = [seconds, least].max
      Rests.rest!(key, seconds, why)
      raise Busy.new("#{key}: #{why}, asked again later", wait: why == 429 ? seconds : nil)
    end

    # The first few whose size is not told, by the head of the file; the rest of such are left.
    def measured(photos)
      known, unknown = photos.partition { _1.width.to_i.positive? && _1.height.to_i.positive? }
      sized = unknown.first(MEASURED).select { |one| one.width, one.height = size(one) }
      photos.select { known.include?(_1) || sized.include?(_1) }
    end

    def size(photo)
      head = Http.follow(photo.url, headers: { 'Accept' => 'image/*' }, max_bytes: HEAD)
      picture = Picture.read(head.body) if head.success?
      [picture.width, picture.height] if picture
    rescue Error, *Http::FAILURES
      nil
    end

    # In the order of the bank, the third of an author and on — at the end.
    def spread(photos)
      seen = Hash.new(0)
      photos.partition { _1.author.nil? || (seen[_1.author] += 1) <= OF_AUTHOR }.flatten
    end

    # The licence by the address of its text; anything else as it is.
    def licence_by(url)
      case url.to_s
      when %r{/publicdomain/zero/} then 'cc0'
      when %r{/publicdomain/mark/}, %r{/public-domain/pdm} then 'pdm'
      when %r{/licenses/(by(?:-sa)?)/(\d\.\d)} then "cc-#{Regexp.last_match(1)} #{Regexp.last_match(2)}"
      else url.to_s
      end
    end

    def https(url) = url.to_s.sub(/\Ahttp:/, 'https:')

    def plain(html) = CGI.unescapeHTML(html.to_s.gsub(/<[^>]*>/, ' ')).gsub(/[[:space:]]+/, ' ').strip

    # The title first, then the tags: the beginning weighs more.
    def text(*parts) = parts.flatten.compact.join(', ')
  end
end
