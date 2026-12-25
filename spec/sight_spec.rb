# frozen_string_literal: true

require 'photo_finder/sight'

RSpec.describe PhotoFinder::Sight do
  # A sight that knows its pictures: the words of each and how near it is to them.
  let(:eyes) do
    Class.new do
      def initialize(known) = @known = known

      # The first number is the likeness, the others tell the words apart.
      def words(text) = axis(text)

      def picture(bytes)
        text, near = @known.fetch(bytes) { return }
        axis(text).map { _1 * near }
      end

      def axis(text) = Array.new(64) { |i| i == text.sum % 64 ? 1.0 : 0.0 }
    end
  end
  let(:pictures) { { cup: scene(1), bridge: scene(2), dim: scene(3), jug: scene(4) } }

  def find(see = 'cup', **) = PhotoFinder.find({ see: see, ** })

  before do
    keys(PIXABAY_API_KEY: 'pixa-secret')
    answers(/commons\.wikimedia\.org/, {})
    PhotoFinder.config.models = folder
    described_class.forget!
  end

  after { described_class.forget! }

  describe 'the choice' do
    before do
      PhotoFinder.sight = eyes.new(pictures[:cup] => ['cup', 0.12], pictures[:bridge] => ['cup', 0.01], pictures[:dim] => ['cup', 0.05], pictures[:jug] => ['jug', 0.1])
    end

    def offered(*names)
      answers(pixabay, hits(**names.to_h { [_1, 'cup'] }))
      names.each do |name|
        small(name, pictures[name])
        file(name)
      end
    end

    it 'takes what shows the thing, whatever is said of the others' do
      offered(:bridge, :dim, :jug, :cup)
      result = find(not: ['jug'])

      expect(result.about).to include('page' => 'https://pixabay.com/photos/cup/', 'sure' => true, 'sight' => 0.12)
      expect(WebMock).to have_requested(:get, 'https://pixabay.com/get/cup.jpg').once
    end

    it 'takes one it is not sure of only when there is no other, and never what shows something else' do
      offered(:bridge, :dim)
      expect(find.about).to include('page' => 'https://pixabay.com/photos/dim/', 'sure' => false, 'sight' => 0.05)

      PhotoFinder.config.store = PhotoFinder::Store::Memory.new
      offered(:bridge, :jug)
      expect(find(not: ['jug']).about).to include('placeholder' => true, 'reason' => /the sight sees something else/)
    end

    it 'looks at no more pictures than told' do
      offered(:dim, :bridge, :jug, :cup)
      PhotoFinder.config.glances = 0

      expect(find.about).to include('bank' => 'pixabay', 'sure' => false)
    end

    it 'looks at the next pictures only when none of the first shows the thing' do
      names = %i[one two three four five]
      known = names.each_with_index.to_h { |name, i| [scene(10 + i), ['cup', name == :five ? 0.12 : 0.05]] }
      PhotoFinder.sight = eyes.new(known)
      answers(pixabay, hits(**names.to_h { [_1, 'cup'] }))
      looks = names.each_with_index.map { |name, i| small(name, scene(10 + i)) && file(name) }

      expect(looks.size).to eq(5)
      expect(find.about).to include('page' => 'https://pixabay.com/photos/five/', 'sure' => true)
    end

    it 'says why it is not sure' do
      offered(:dim)

      expect(find.about).to include('sure' => false, 'doubt' => 'the picture is not near enough to the words')
    end

    it 'goes on without a sight that fails' do
      offered(:cup)
      PhotoFinder.sight = Class.new { def picture(_) = raise('no memory') }.new

      expect(find.about).to include('page' => 'https://pixabay.com/photos/cup/', 'sure' => false)
    end

    it 'takes two pictures of one idea for alike' do
      used = PhotoFinder::Used.new
      photo = ->(name) { PhotoFinder::Photo.new(page: name, about: name) }

      expect(used.take!(photo.call('one'), eye: [0.6, 0.8])).to be(true)
      expect(used.take!(photo.call('two'), eye: [0.61, 0.79])).to be(false)
      expect(used.take!(photo.call('three'), eye: [1.0, 0.0])).to be(true)
    end
  end

  it 'keeps what it saw in a picture, in the store of the application too' do
    sight = described_class.allocate
    store = Class.new(Hash) do
      def read(key) = self[key]
      def write(key, value, **) = self[key] = value
      def increment(*, **) = 1
    end.new
    PhotoFinder.config.store = store
    glances = PhotoFinder::Looking::Glances
    glances.write(sight, 'https://pixabay.com/photos/kept/', [0.6, -0.8])
    glances.instance_variable_set(:@memory, nil)

    expect(store.size).to eq(1)
    expect(glances.read(sight, 'https://pixabay.com/photos/kept/')).to match([be_within(0.001).of(0.6), be_within(0.001).of(-0.8)])
    expect(glances.read(eyes.new({}), 'https://pixabay.com/photos/kept/')).to be_nil
  end

  describe 'its model' do
    let(:source) { "#{described_class::SOURCE}one.bin" }
    let(:told) { [] }

    before do
      stub_const("#{described_class}::FILES", { 'one.bin' => [5, Digest::SHA256.hexdigest('whole')] })
      allow(described_class).to receive(:gems!)
      allow(described_class).to receive(:new).and_return(eyes.new({}))
      PhotoFinder.config.logger = Logger.new(StringIO.new).tap { |log| allow(log).to receive(:warn) { told << _1 } }
      PhotoFinder.sight = true
    end

    def path = File.join(folder, described_class::NAME, 'one.bin')

    it 'is fetched once, told of, and taken from the folder then' do
      stub_request(:get, source).to_return(body: 'whole')
      Array.new(3) { Thread.new { described_class.prepare! } }.each(&:join)
      described_class.forget!

      expect(PhotoFinder.config.eyes).not_to be_nil
      expect(WebMock).to have_requested(:get, source).once
      expect(File.binread(path)).to eq('whole')
      expect(told).to contain_exactly(/fetched once: 0 MB from https:/)
    end

    it 'is thrown away when it is not the one expected' do
      stub_request(:get, source).to_return(body: 'wrong')

      expect { described_class.prepare! }.to raise_error(PhotoFinder::Error, /thrown away/)
      expect(Dir.children(File.dirname(path))).to eq([])
    end

    it 'does not hold up the search while it does not come' do
      stub_request(:get, source).to_timeout
      answers(pixabay, hits(cup: 'cup'))
      file('cup')

      expect(find.about).to include('page' => 'https://pixabay.com/photos/cup/', 'sure' => false)
      sleep(0.05) until told.any? { _1.include?('without the sight') }
      expect(find.about).to include('sure' => false)
      expect(WebMock).to have_requested(:get, source).once
    end

    it 'names the command when the bundle has not its gems' do
      allow(described_class).to receive(:gems!).and_call_original
      allow(described_class).to receive(:require).and_raise(LoadError)
      ENV['BUNDLE_GEMFILE'] = 'Gemfile'

      expect { described_class.prepare! }.to raise_error(PhotoFinder::Error, /bundle exec photo_finder sight/)
    end
  end

  it 'loads nothing of it till it is wanted' do
    code = "require 'photo_finder'; PhotoFinder.config.eyes; print defined?(PhotoFinder::Sight).inspect, defined?(OnnxRuntime).inspect"
    lib = File.expand_path('../lib', __dir__)

    expect(IO.popen([{ 'PHOTO_FINDER_SIGHT' => nil }, RbConfig.ruby, '-I', lib, '-e', code], &:read)).to eq('nilnil')
  end
end
