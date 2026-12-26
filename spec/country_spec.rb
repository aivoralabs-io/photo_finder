# frozen_string_literal: true

require 'photo_finder/sight'

RSpec.describe 'A photo of the country asked for' do
  # A sight that sees in a picture what it is told: { bytes => { words => how near } }.
  let(:eyes) do
    Class.new do
      def initialize(known) = @known = known
      def words(text) = Array.new(400) { |i| i == number(text) ? 1.0 : 0.0 }
      def number(text) = (@numbers ||= {})[text] ||= @numbers.size

      def picture(bytes)
        seen = @known.fetch(bytes, {}).transform_keys { number(_1) }
        Array.new(400) { |i| seen.fetch(i, 0.0) }
      end
    end
  end
  let(:shown) { { 'baker' => 0.12, 'a person' => 0.1 } }

  before do
    keys(PIXABAY_API_KEY: 'pixa-secret')
    answers(/commons\.wikimedia\.org/, {})
  end

  def find(**) = PhotoFinder.find({ see: 'baker', ** })

  # named: what the bank has for the words with the name of the country; any: for the words alone. name => [tags, what is seen]
  def offer(any: {}, named: {}, eyes: true)
    seen = [*named, *any].each_with_index.to_h do |(name, (_, sees)), i|
      small(name, scene(i + 1))
      file(name)
      [scene(i + 1), sees || shown]
    end
    { 'baker' => any, 'baker ukraine' => named }.each do |words, photos|
      stub_request(:get, pixabay).with(query: hash_including('q' => words)).to_return(body: hits(**photos.transform_values(&:first)).to_json)
    end
    PhotoFinder.sight = self.eyes.new(seen) if eyes
  end

  def page(name) = "https://pixabay.com/photos/#{name}/"

  describe 'by its source' do
    it 'comes first, though another one shows the thing better' do
      offer(named: { lviv: ['baker, bread, lviv', { 'baker' => 0.09 }] }, any: { better: ['baker, bread', { 'baker' => 0.2 }] })

      expect(find(country: 'ukraine').about).to include('page' => page('lviv'), 'country' => 'ukraine', 'country_by' => ['lviv'], 'sure' => true)
      expect(find.about).to include('page' => page('better'), 'sure' => true).and not_include('country')
    end

    it 'is never sure when no country is named' do
      offer(any: { baker: ['baker, bread'] })
      about = find(country: 'Ukraine').about

      expect(about).to include('page' => page('baker'), 'sure' => false, 'doubt' => 'no country is named')
      expect(about).not_to have_key('country')
      expect(about['counts']).to eq('no country is named' => 1)
    end

    it 'does not come when another country is named, by the tags or by the place, and the reason is told' do
      offer(any: { asia: ['baker, bread, hanoi'], north: ['baker, bread, Norwegian'] })

      expect(find(country: 'ukraine').about).to include('placeholder' => true, 'reason' => 'the source names another country: vietnam, norway', 'counts' => { 'another country is named' => 2 })
      expect(find(country: 'norway').about).to include('page' => page('north'), 'country' => 'norway')
    end

    it 'is not sure when another country is named too' do
      offer(named: { both: ['baker, kyiv, poland'] })

      expect(find(country: 'ukraine').about).to include('country' => 'ukraine', 'sure' => false, 'doubt' => 'named too: poland')
    end

    it 'is of anywhere when the name of a country is in the words of the task' do
      offer(any: { fries: ['baker, bread, french'] })

      expect(find(country: 'ukraine', context: ['french']).about).to include('page' => page('fries'), 'doubt' => 'no country is named')
    end

    it 'is chosen without the sight too, and another one goes on with the same country' do
      offer(named: { one: ['baker, bread, kyiv'], two: ['baker, bread, odesa'] }, any: { other: ['baker, bread'] }, eyes: false)
      first = find(country: 'ukraine')
      second = PhotoFinder.another(first)

      expect([first, second].map { _1.about['page'] }).to contain_exactly(page('one'), page('two'))
      expect(second.about).to include('country' => 'ukraine')
    end
  end

  describe PhotoFinder::Countries do
    it 'knows the names of countries, and those the settings add in any language' do
      PhotoFinder.config.countries = { 'Ukraine' => { towns: ['drohobych'], uk: ['львів'] }, 'atlantis' => ['atlantis', 'old harbour'] }
      known = described_class.current

      expect(known.named('Ринок, Львів; the old harbour of São Paulo, in New Zealand')).to eq(['ukraine', 'atlantis', 'brazil', 'new zealand'])
      expect(known.named('new shoes, polish, york')).to be_empty
      expect([known.key('Kyiv'), known.key('Atlantis'), known.key('nowhere'), known.key('')]).to eq(['ukraine', 'atlantis', nil, nil])
    end

    it 'turns down a task of a country nobody knows' do
      expect { find(country: 'atlantis') }.to raise_error(PhotoFinder::TaskError, /no country atlantis: name it in config\.countries/)
    end
  end

  describe 'somebody on it' do
    it 'must be seen when the task says so' do
      offer(any: { engine: ['baker, engine', { 'baker' => 0.2, 'a machine' => 0.11, 'a man' => 0.05 }], man: ['baker, man'] })

      expect(find.about['page']).to eq(page('engine'))
      expect(find(must_show: 'person').about).to include('page' => page('man'), 'counts' => { 'nobody is seen on it' => 1 })
    end

    it 'is a doubt when it is not sure' do
      offer(any: { hands: ['baker, hands', { 'baker' => 0.2, 'food on a table' => 0.11, 'a man' => 0.1 }] })

      expect(find(must_show: 'person').about).to include('sure' => false, 'doubt' => 'it is not sure that somebody is on it')
    end

    it 'is looked for in a photo taken at the very end too' do
      offer(any: { engine: ['baker, engine', { 'baker' => 0.2, 'a machine' => 0.11 }] })
      PhotoFinder.config.glances = 1
      allow(PhotoFinder.config).to receive(:glances).and_return(0, 0, 1)

      expect(find(must_show: 'person').about).to include('placeholder' => true, 'reason' => /nobody is seen on it/)
    end

    it 'must be named by the source when there is no sight' do
      offer(any: { oven: ['baker, oven'], man: ['baker, man, oven'] }, eyes: false)

      expect(find(must_show: 'person').about['page']).to eq(page('man'))
      expect { find(must_show: 'dog') }.to raise_error(PhotoFinder::TaskError, /must_show: person/)
    end
  end

  describe 'what is not to be there' do
    let(:signs) { { strange: ['an american flag'], own: ['a room'] } }

    it 'is asked of the source alone, or compared with what may be there' do
      offer(any: { soldier: ['baker, soldier'], flag: ['baker, room', { 'baker' => 0.2, 'an american flag' => 0.12, 'a room' => 0.1 }], room: ['baker, table', { 'baker' => 0.1, 'an american flag' => 0.1, 'a room' => 0.12, 'soldier' => 0.3 }] })

      expect(find(not_said: ['soldier'], not_seen: signs).about['page']).to eq(page('room'))
      expect(find(not_said: ['soldier']).about['page']).to eq(page('flag'))
      expect(find(not_said: ['soldier'], not_seen: ['an american flag'], avoid: [page('room')]).about)
        .to include('page' => page('flag'), 'sure' => false, 'doubt' => 'seems to show: an american flag', 'counts' => { 'a word that is not wanted' => 1 })
    end

    it 'is never a people: that is asked of the source only' do
      offer(any: { one: ['baker, bread', { 'baker' => 0.12, 'chinese' => 0.3, 'an african woman' => 0.3 }] })

      expect(find(not: ['chinese', 'an african woman']).about['page']).to eq(page('one'))
      expect { find(not_seen: ['an african woman']) }.to raise_error(PhotoFinder::TaskError, /nobody is judged by looks/)
    end

    it 'is told by two lists' do
      expect { find(not_seen: { foreign: [] }) }.to raise_error(PhotoFinder::TaskError, 'not_seen: strange and own, not foreign')
    end
  end

  it 'gives the check of the application the task too, and takes a reason for a refusal' do
    offer(any: { one: ['baker, bread'] })
    seen = []
    PhotoFinder.config.check = lambda do |_body, extension, task|
      seen << [extension, task.see]
      'too dark'
    end

    expect(find.about['reason']).to include('refused by the check: too dark')
    expect(seen).to eq([%w[jpg baker]])
    PhotoFinder.config.check = proc { |_body, _extension| true }
    expect(find.about['page']).to eq(page('one'))
  end
end
