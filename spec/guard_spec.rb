# frozen_string_literal: true

RSpec.describe PhotoFinder::Guard do
  let(:logged) { [] }
  let(:asked) { [] }

  before do
    lines = logged
    PhotoFinder.config.logger = Object.new.tap { |log| log.define_singleton_method(:warn) { lines << _1 } }
    PhotoFinder.config.key_store = PhotoFinder::KeyStore::EnvFile.new(File.join(folder, '.env'))
    PhotoFinder.config.on_attention { |banks| asked << banks.map(&:key) }
  end

  it 'speaks once of the banks nobody has decided on' do
    keys(PIXABAY_API_KEY: 'pixa-secret')
    PhotoFinder::Keys.ignore(:europeana, true)
    3.times { described_class.call(where: '/photo_finder') }

    expect(asked).to eq([%i[openverse smithsonian]])
    expect(logged).to contain_exactly(match(%r{no key for Openverse, Smithsonian Open Access: .+ at /photo_finder})).and(all(not_include('secret')))
  end

  it 'is silent when each bank has a key or may be done without' do
    keys(PIXABAY_API_KEY: 'a', OPENVERSE_CLIENT_ID: 'b', OPENVERSE_CLIENT_SECRET: 'c')
    %i[europeana smithsonian].each { PhotoFinder::Keys.ignore(_1, true) }

    expect(described_class.call(where: '/')).to be_nil
    expect(logged + asked).to be_empty
  end

  it 'asks again of those ignored when too few banks work' do
    PhotoFinder.config.enough = 20
    PhotoFinder::Keys.asked.each { PhotoFinder::Keys.ignore(_1.key, true) }

    expect(described_class.call(where: '/').map(&:key)).to eq(%i[pixabay openverse smithsonian europeana])
  end

  it 'never raises and can be turned off' do
    PhotoFinder.config.on_attention { raise 'no mail' }
    expect(described_class.call(where: '/')).to be_nil

    PhotoFinder.config.guard = false
    expect(described_class.banks).to be_empty
  end

  it 'keeps the list in the store of the application when that can' do
    store = Class.new do
      def initialize = @out = []
      def read(_name) = nil
      def ignored?(key) = @out.include?(key)
      def ignore!(key) = @out << key
      def unignore!(key) = @out.delete(key)
    end.new
    PhotoFinder.config.key_store = store
    PhotoFinder::Keys.ignore(:pixabay, true)

    expect(PhotoFinder::Keys.state(PhotoFinder::Banks[:pixabay])).to eq(:ignored)
    PhotoFinder::Keys.ignore(:pixabay, false)
    expect(PhotoFinder::Keys.state(PhotoFinder::Banks[:pixabay])).to eq(:undecided)
  end
end
