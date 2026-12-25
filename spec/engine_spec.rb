# frozen_string_literal: true

require 'open3'

RSpec.describe 'PhotoFinder::Engine' do
  # In a Ruby of its own: Rails stays out of the other examples.
  let(:application) do
    <<~RUBY
      require 'logger'
      require 'rails'
      require 'action_controller/railtie'
      require 'photo_finder'
      KEPT = {}.tap { |kept| kept.singleton_class.class_eval { alias_method :read, :[]; alias_method :write, :[]= } }
      class Shop < Rails::Application
        config.eager_load = false
        config.secret_key_base = 'x' * 64
        config.hosts.clear
        config.logger = Logger.new(LOGGED = StringIO.new)
        config.cache_store = :memory_store
      end
      asked = Queue.new
      PhotoFinder.configure do |config|
        config.logger = nil
        config.key_store = KEPT
        config.authenticate { |request| request.params['who'] == 'admin' }
        config.on_attention { |banks| asked << banks.map(&:key) }
      end
      Shop.initialize!
      Shop.routes.draw { mount PhotoFinder::Engine => '/keys' }
      code = ->(path) { Shop.call(Rack::MockRequest.env_for(path)).first }
      puts [asked.pop(timeout: 5).first, PhotoFinder::Engine.path, code.('/keys?who=admin'), code.('/keys')].inspect

      PhotoFinder.banks.first.define_singleton_method(:check) { |*| :works }
      cookie = Shop.call(Rack::MockRequest.env_for('/keys?who=admin'))[1]['set-cookie'][/\\A[^;]+/]
      save = lambda do |path|
        body = JSON.generate(bank: 'pixabay', values: { PIXABAY_API_KEY: 'very-secret' })
        code, _, told = Shop.call(Rack::MockRequest.env_for(path, method: 'POST', input: body, 'CONTENT_TYPE' => 'application/json',
          'HTTP_ORIGIN' => 'http://example.org', 'HTTP_HOST' => 'example.org', 'HTTP_COOKIE' => cookie,
          'HTTP_X_PHOTO_FINDER_TOKEN' => cookie.split('=', 2).last))
        [code, told.each.to_a.join.include?('very-secret')]
      end
      puts [save.('/keys/save'), KEPT.size, save.('/keys/save?who=admin'), KEPT, Shop::LOGGED.string.include?('very-secret')].inspect
    RUBY
  end

  it 'is mounted in an application, asks who enters, and the guard speaks after the start' do
    out, = Open3.capture2e({ 'RAILS_ENV' => 'development' }, RbConfig.ruby, '-Ilib', '-e', application)

    expect(out.lines.last(2)).to eq([%([:pixabay, "/keys", 200, 404]\n),
                                     "#{[[404, false], 0, [200, false], { 'PIXABAY_API_KEY' => 'very-secret' }, false].inspect}\n"])
  end

  it 'is not there without Rails' do
    expect(defined?(PhotoFinder::Engine)).to be_nil
  end
end
