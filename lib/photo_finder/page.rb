# frozen_string_literal: true

require 'cgi/escape'
require 'json'
require 'openssl'
require 'securerandom'

module PhotoFinder
  # The page where a person gives the keys of the banks, one bank at a time, and says which ones are not needed. One Rack
  # application for two doors: Local, on the computer of a developer, see Server, and Guarded, in an application, see Engine.
  # A value goes only in: it is never sent back, told or logged.
  class Page
    FOLDER = File.join(__dir__, 'page')
    # the most a request may bring
    LARGEST = 8 * 1024
    COOKIE = 'photo_finder_page'
    HEADERS = { 'cache-control' => 'no-store', 'referrer-policy' => 'no-referrer', 'x-content-type-options' => 'nosniff',
                'x-frame-options' => 'DENY', 'cross-origin-opener-policy' => 'same-origin',
                'x-robots-tag' => 'noindex' }.freeze
    TOKEN = /\A[A-Za-z0-9_-]{32,64}\z/
    # a sign that could end the script it stands in
    ESCAPED = ('\\' + 'u003c').freeze # rubocop:disable Style/StringConcatenation

    # What the doors have in common.
    module Door
      module_function

      def same?(one, other)
        one = one.to_s
        other = other.to_s
        !one.empty? && one.bytesize == other.bytesize && OpenSSL.fixed_length_secure_compare(one, other)
      end

      def cookie(env)
        env['HTTP_COOKIE'].to_s.split(/;\s*/).filter_map { |pair| pair.split('=', 2) if pair.include?('=') }.to_h[COOKIE]
      end
    end

    # Only whoever was sent here by the command: the first address has a word that works once and is changed for a cookie.
    class Local
      def initialize(host:)
        @host = host
        @once = SecureRandom.urlsafe_base64(32)
        @token = SecureRandom.urlsafe_base64(32)
        @lock = Mutex.new
      end

      def address = "http://#{@host}/?once=#{@once}"

      # An answer to give at once, or nil — come in. A page of another site that found the port has another Host.
      def call(env)
        return Page.nothing unless env['HTTP_HOST'] == @host
        return if Door.same?(Door.cookie(env), @token)

        given = env['QUERY_STRING'].to_s[/(?:\A|&)once=([\w-]+)/, 1]
        return Page.nothing unless env['REQUEST_METHOD'] == 'GET' && @lock.synchronize { spent?(given) }

        [303, HEADERS.merge('location' => '/', 'set-cookie' => "#{COOKIE}=#{@token}; Path=/; HttpOnly; SameSite=Strict"), []]
      end

      def token(_env) = @token
      def ours?(env) = env['HTTP_ORIGIN'] == "http://#{@host}"
      def cookie(_env, _token) = {}

      private

      def spent?(given)
        return false unless Door.same?(given, @once)

        @once = nil
        true
      end
    end

    # In an application: closed till it says who may enter (config.authenticate), and over https only in production.
    class Guarded
      def initialize(production: -> { false }, request: ->(env) { env })
        @production = production
        @request = request
      end

      def call(env)
        return closed('config.authenticate is not given') unless PhotoFinder.config.authenticate
        return closed('it is open over https only') if @production.call && !https?(env)

        Page.nothing unless PhotoFinder.config.authenticate.call(@request.call(env))
      rescue StandardError => e
        closed("config.authenticate: #{e.class}")
      end

      # The one of the cookie, or a new one. It says nothing of who the person is: only that the page itself sends the request.
      def token(env)
        known = Door.cookie(env)
        known&.match?(TOKEN) ? known : SecureRandom.urlsafe_base64(32)
      end

      def ours?(env)
        [env['HTTP_HOST'], env['HTTP_X_FORWARDED_HOST']].compact.any? do |host|
          env['HTTP_ORIGIN'] == "http#{'s' if https?(env)}://#{host}"
        end
      end

      def cookie(env, token)
        path = env['SCRIPT_NAME'].to_s.empty? ? '/' : env['SCRIPT_NAME']
        { 'set-cookie' => "#{COOKIE}=#{token}; Path=#{path}; HttpOnly; SameSite=Strict#{'; Secure' if https?(env)}" }
      end

      private

      def https?(env)
        env['rack.url_scheme'] == 'https' || env['HTTPS'] == 'on' || env['HTTP_X_FORWARDED_PROTO'].to_s[/\A\w+/] == 'https'
      end

      def closed(why)
        PhotoFinder.log(:warn, "the page of keys is closed: #{why}")
        Page.nothing
      end
    end

    def self.nothing = [404, HEADERS.merge('content-type' => 'text/plain; charset=utf-8'), ['Not found']]

    def initialize(door) = @door = door

    def call(env)
      refused = @door.call(env)
      return refused if refused

      path = env['PATH_INFO'].to_s.delete_suffix('/')
      case env['REQUEST_METHOD']
      when 'GET', 'HEAD' then path.empty? ? page(env) : Page.nothing
      when 'POST' then change(env, path)
      else Page.nothing
      end
    rescue StandardError => e
      # its message could have a value in it
      PhotoFinder.log(:warn, "the page of keys: #{e.class}")
      json(500, { ok: false, why: 'failed' })
    end

    private

    def page(env)
      token = @door.token(env)
      nonce = SecureRandom.base64(18)
      locale = locale(env)
      told = { token: token, base: env['SCRIPT_NAME'].to_s, words: Texts.page(locale), banks: banks(locale) }
      parts = { 'nonce' => nonce, 'locale' => locale, 'title' => CGI.escapeHTML(told[:words].fetch('title')),
                'style' => part('page.css'), 'script' => part('page.js'),
                'told' => JSON.generate(told, script_safe: true).gsub('<') { ESCAPED } }
      body = part('page.html').gsub(/\{\{(\w+)\}\}/) { parts.fetch(Regexp.last_match(1)) }
      rules = "default-src 'none'; script-src 'nonce-#{nonce}'; style-src 'nonce-#{nonce}'; connect-src 'self'; " \
              "base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
      headers = { 'content-type' => 'text/html; charset=utf-8', 'content-security-policy' => rules }
      [200, HEADERS.merge(headers, @door.cookie(env, token)), [body]]
    end

    def change(env, path)
      sent = Door.same?(env['HTTP_X_PHOTO_FINDER_TOKEN'], Door.cookie(env))
      return json(403, { ok: false, why: 'stale' }) unless sent && @door.ours?(env)

      told = body(env) or return json(400, { ok: false, why: 'failed' })
      bank = Keys.named.find { _1.key.to_s == told['bank'] } or return Page.nothing
      done = act(path, bank, told)
      done ? json(200, { ok: true, **done, banks: banks(locale(env)) }) : Page.nothing
    rescue Keys::Wrong => e
      json(422, { ok: false, why: e.why.to_s })
    end

    def act(path, bank, told)
      case path
      when '/save'
        Keys.save(bank, told['values'].is_a?(Hash) ? told['values'] : {})
        { check: bank.check }
      when '/check' then { check: bank.check }
      when '/register'
        Keys.register(bank, told['email'].to_s.strip)
        {}
      when '/ignore'
        Keys.ignore(bank.key, told['ignore'] == true)
        {}
      end
    end

    def body(env)
      return unless env['CONTENT_TYPE'].to_s.start_with?('application/json')

      input = env['rack.input']
      # config.authenticate may have read it
      input.rewind if input.respond_to?(:rewind)
      text = input&.read(LARGEST + 1).to_s
      told = JSON.parse(text) if text.bytesize <= LARGEST
      told if told.is_a?(Hash)
    rescue JSON::ParserError
      nil
    end

    # What the page knows of the banks: of a value only whether it is there.
    def banks(locale)
      Keys.named.map do |bank|
        texts = bank.texts(locale)
        fields = bank.fields.map do |field|
          { **field, title: texts[:fields][field[:name]], there: !PhotoFinder.config.key(field[:name]).nil? }
        end
        { key: bank.key, state: Keys.state(bank), title: texts[:title], purpose: texts[:purpose], steps: texts[:steps],
          url: bank.url, terms: bank.terms_url, registers: bank.registers?, fields: fields }
      end
    end

    def locale(env) = (PhotoFinder.config.locale || Texts.choose(env['HTTP_ACCEPT_LANGUAGE'])).to_s
    def json(code, told) = [code, { **HEADERS, 'content-type' => 'application/json' }, [JSON.generate(told)]]
    def part(name) = File.read(File.join(FOLDER, name), encoding: 'UTF-8')
  end
end
