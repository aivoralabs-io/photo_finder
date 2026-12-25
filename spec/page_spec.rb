# frozen_string_literal: true

require 'photo_finder/server'

RSpec.describe PhotoFinder::Page do
  let(:env_file) { File.join(folder, '.env') }
  let(:logged) { [] }

  def request(page, verb, path, body = nil, **headers)
    path, query = path.split('?', 2)
    page.call({ 'REQUEST_METHOD' => verb, 'PATH_INFO' => path, 'QUERY_STRING' => query.to_s, 'SCRIPT_NAME' => '',
                'rack.url_scheme' => 'http', 'CONTENT_TYPE' => ('application/json' if body),
                'rack.input' => StringIO.new(body.is_a?(String) ? body : body.to_json) }.merge(headers.transform_keys(&:to_s)))
  end

  before do
    PhotoFinder.config.key_store = PhotoFinder::KeyStore::EnvFile.new(env_file)
    lines = logged
    PhotoFinder.config.logger = Object.new.tap { |log| %i[info warn].each { |level| log.define_singleton_method(level) { lines << _1 } } }
  end

  describe 'on the computer of a developer' do
    let(:host) { '127.0.0.1:4000' }
    let(:door) { described_class::Local.new(host: host) }
    let(:page) { described_class.new(door) }
    let(:cookie) { request(page, 'GET', door.address.delete_prefix("http://#{host}"), HTTP_HOST: host)[1]['set-cookie'][/\A[^;]+/] }
    let(:own) { { HTTP_HOST: host, HTTP_ORIGIN: "http://#{host}", HTTP_COOKIE: cookie, HTTP_X_PHOTO_FINDER_TOKEN: cookie.split('=', 2).last } }

    def post(path, body, **changed) = request(page, 'POST', path, body, **own, **changed)
    def told(answer) = JSON.parse(answer.last.join)

    it 'lets in once by the address, then by the cookie, and nobody else' do
      address = door.address.delete_prefix("http://#{host}")

      expect(request(page, 'GET', '/', HTTP_HOST: host).first).to eq(404)
      expect(request(page, 'GET', address, HTTP_HOST: 'evil.example:4000').first).to eq(404)
      expect(request(page, 'GET', address, HTTP_HOST: host)).to match([303, include('location' => '/', 'set-cookie' => /HttpOnly; SameSite=Strict/), []])
      expect(request(page, 'GET', address, HTTP_HOST: host).first).to eq(404)
    end

    it 'shows the banks in the language of the browser, and no value of a key' do
      File.write(env_file, "SMITHSONIAN_API_KEY=smith-secret\n")
      code, headers, body = request(page, 'GET', '/', **own, HTTP_ACCEPT_LANGUAGE: 'uk-UA,uk;q=0.9,en;q=0.5')

      expect(code).to eq(200)
      expect(headers).to include('cache-control' => 'no-store', 'content-security-policy' => /default-src 'none'/)
      expect(body.join).to include('Ключі фотобанків', 'SMITHSONIAN_API_KEY').and not_include('smith-secret')
      expect(body.join).not_to match(/\{\{\w+\}\}/)
    end

    it 'saves a key, tries it and does not send it back' do
      File.write(env_file, "OTHER=stays\nPIXABAY_API_KEY=old\n")
      answers(pixabay, hits(flower: 'flower'))
      answer = post('/save', { bank: 'pixabay', values: { PIXABAY_API_KEY: ' new-secret ' } })

      expect(told(answer)).to include('ok' => true, 'check' => 'works')
      expect(answer.last.join + logged.join).not_to include('new-secret')
      expect(File.read(env_file)).to eq("OTHER=stays\nPIXABAY_API_KEY=new-secret\n")
      expect(File.stat(env_file).mode & 0o777).to eq(0o600)
    end

    it 'tells that the bank refuses a key, or does not answer' do
      stub_request(:get, pixabay).to_return(status: 400)
      expect(told(post('/save', { bank: 'pixabay', values: { PIXABAY_API_KEY: 'wrong' } }))).to include('check' => 'refused')

      stub_request(:get, pixabay).to_return(status: 500)
      expect(told(post('/check', { bank: 'pixabay' }))).to include('check' => 'no_answer')
    end

    it 'takes nothing from another page, another program or with another name' do
      body = { bank: 'pixabay', values: { PIXABAY_API_KEY: 'x' } }

      expect(post('/save', body, HTTP_HOST: 'evil.example').first).to eq(404)
      expect(post('/save', body, HTTP_ORIGIN: 'http://evil.example').first).to eq(403)
      expect(post('/save', body, HTTP_ORIGIN: nil).first).to eq(403)
      expect(post('/save', body, HTTP_X_PHOTO_FINDER_TOKEN: 'a' * 43).first).to eq(403)
      expect(post('/save', body, HTTP_COOKIE: nil).first).to eq(404)
      expect(post('/save', body, CONTENT_TYPE: 'text/plain').first).to eq(400)
      expect(post('/save', { bank: 'pixabay', values: { PIXABAY_API_KEY: 'x' * 9000 } }).first).to eq(400)
      expect(post('/save', { bank: 'nobody', values: {} }).first).to eq(404)
      expect(post('/other', { bank: 'pixabay' }).first).to eq(404)
      expect(told(post('/save', { bank: 'pixabay', values: { PATH: 'x' } }))).to eq('ok' => false, 'why' => 'empty')
      expect(told(post('/save', { bank: 'pixabay', values: { PIXABAY_API_KEY: "a\nPATH=b" } }))).to eq('ok' => false, 'why' => 'wrong')
      expect(File).not_to exist(env_file)
    end

    it 'ignores a bank and takes it back' do
      expect(told(post('/ignore', { bank: 'europeana', ignore: true }))['banks']).to include(include('key' => 'europeana', 'state' => 'ignored'))
      expect(told(post('/ignore', { bank: 'europeana', ignore: false }))['banks']).to include(include('key' => 'europeana', 'state' => 'undecided'))
    end

    it 'registers at Openverse by a mail, once' do
      asked = stub_request(:post, 'https://api.openverse.org/v1/auth_tokens/register/')
              .with(body: hash_including('email' => 'somebody@site.example')).to_return(body: { client_id: 'id-secret', client_secret: 'very-secret' }.to_json)

      expect(told(post('/register', { bank: 'openverse', email: 'nobody' }))).to include('why' => 'wrong_email')
      expect(told(post('/register', { bank: 'openverse', email: 'somebody@site.example' }))['banks']).to include(include('key' => 'openverse', 'state' => 'ready'))
      expect(told(post('/register', { bank: 'openverse', email: 'somebody@site.example' }))).to include('why' => 'there')
      expect(File.read(env_file)).to eq("OPENVERSE_CLIENT_ID=id-secret\nOPENVERSE_CLIENT_SECRET=very-secret\n")
      expect(asked).to have_been_requested.once
    end
  end

  describe 'in an application' do
    let(:page) { described_class.new(described_class::Guarded.new(production: -> { production })) }
    let(:production) { false }

    it 'is closed till the application says who may enter' do
      expect(request(page, 'GET', '/').first).to eq(404)
      expect(logged).to include(/config\.authenticate is not given/)

      PhotoFinder.config.authenticate { |env| env['HTTP_X_ADMIN'] == 'yes' }
      expect(request(page, 'GET', '/').first).to eq(404)
      expect(request(page, 'GET', '/', HTTP_X_ADMIN: 'yes').first).to eq(200)

      PhotoFinder.config.authenticate { raise 'no database' }
      expect(request(page, 'GET', '/').first).to eq(404)
    end

    it 'takes a change only from its own page' do
      PhotoFinder.config.authenticate { true }
      cookie = request(page, 'GET', '/', HTTP_HOST: 'site.example')[1]['set-cookie'][/\A[^;]+/]
      own = { HTTP_HOST: 'site.example', HTTP_ORIGIN: 'http://site.example', HTTP_COOKIE: cookie, HTTP_X_PHOTO_FINDER_TOKEN: cookie.split('=', 2).last }
      body = { bank: 'europeana', ignore: true }

      expect(request(page, 'POST', '/ignore', body, **own).first).to eq(200)
      expect(request(page, 'POST', '/ignore', body, **own, HTTP_ORIGIN: 'http://evil.example').first).to eq(403)
      expect(request(page, 'POST', '/ignore', body, **own, HTTP_X_PHOTO_FINDER_TOKEN: '').first).to eq(403)
    end

    context 'when in production' do
      let(:production) { true }

      it 'is open over https only' do
        PhotoFinder.config.authenticate { true }

        expect(request(page, 'GET', '/').first).to eq(404)
        expect(request(page, 'GET', '/', HTTPS: 'on')).to match([200, include('set-cookie' => /; Secure\z/), anything])
      end
    end
  end

  it 'is served on this computer only' do
    server = PhotoFinder::Server.new
    running = Thread.new { server.run }
    address = URI(server.address)
    ask = lambda do |*lines|
      TCPSocket.open(address.host, address.port) do |socket|
        socket.write("#{[*lines, "Host: #{address.host}:#{address.port}"].join("\r\n")}\r\n\r\n")
        socket.read
      end
    end
    entered = ask.call("GET #{address.request_uri} HTTP/1.1")
    shown = ask.call('GET / HTTP/1.1', "Cookie: #{entered[/set-cookie: ([^;]+)/, 1]}")

    expect(address.host).to eq('127.0.0.1')
    expect([entered, shown, ask.call('GARBAGE')].map { _1[/ (\d{3}) /, 1] }).to eq(%w[303 200 400])
  ensure
    server&.stop
    running&.join(3)
  end

  it 'has the same words in every language' do
    names = ->(told) { told.flat_map { |name, value| value.is_a?(Hash) ? names.call(value).map { "#{name}.#{_1}" } : [name] } }
    all = PhotoFinder::Texts.folders.flat_map { Dir[File.join(_1, '*.yml')] }.to_h { [File.basename(_1), names.call(YAML.load_file(_1))] }

    expect(all.values.uniq.size).to eq(1)
    expect(all.values.first).to include(*PhotoFinder.banks.map { "banks.#{_1.key}.purpose" })
  end
end
