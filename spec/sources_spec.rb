# frozen_string_literal: true

require 'logger'
require 'photo_finder/rspec'

RSpec.describe PhotoFinder::Sources do
  let(:commons) { /commons\.wikimedia\.org/ }
  let(:sources) { PhotoFinder.config.sources }
  let(:log) { StringIO.new }
  # A source that remembers what it was asked and told.
  let(:library) do
    Class.new(PhotoFinder::Source) do
      attr_reader :asked, :told
      attr_accessor :rows, :bodies, :gives, :never, :ready

      def initialize
        @asked = []
        @told = []
        @rows = []
        @bodies = {}
        @gives = true
        @never = []
        @ready = true
        super
      end

      def ready? = ready
      def licences = ['our own']
      def banned = never

      def search(ask)
        @asked << ask
        rows
      end

      def file(photo) = bodies[photo.id]

      def taken(photo, task)
        @told << [:taken, photo.id, task.ident]
        gives.respond_to?(:call) ? gives.call(photo) : gives
      end

      def released(photo, _task) = @told << [:released, photo.id]
      def refused(photo, _task, reason) = @told << [:refused, photo.id, reason]
    end.new
  end

  before do
    keys(PIXABAY_API_KEY: 'pixa-secret')
    answers(commons, {})
    answers(pixabay, hits(bank: 'coffee, cup'))
    file('bank')
    PhotoFinder.config.logger = Logger.new(log)
  end

  def find(see = 'cup of coffee', **) = PhotoFinder.find({ see: see, ** })

  # A photo the source has the file of.
  def own(id, about: 'cup of coffee', body: jpeg(1280, 853), **told)
    library.bodies[id] = body
    { id: id, about: about, licence: 'cc0', width: 1280, height: 853, ** told }
  end

  describe 'the order' do
    it 'asks a source of a higher priority before the banks, and those not at all when it has the thing' do
      library.rows = [own(7, bank: 'pixabay', page: 'https://photos.site.local/7', author: 'Ann')]
      sources.register(:mine, library, priority: 10)
      about = find.about

      expect(about).to include('source' => 'mine', 'bank' => 'pixabay', 'id' => 7, 'page' => 'https://photos.site.local/7', 'author' => 'Ann')
      expect(WebMock).not_to have_requested(:get, pixabay)
    end

    it 'asks one below the banks only when they have nothing' do
      library.rows = [own(7)]
      sources.register(:mine, library, priority: -1)

      expect(find.about['bank']).to eq('pixabay')
      expect(library.asked).to be_empty
      expect(find('cup of tea', neighbours: ['cup of coffee']).about['bank']).to eq('pixabay')
      answers(pixabay, hits)
      expect(find('cup of coffee', min_width: 1201).about['source']).to eq('mine')
    end

    it 'changes the priority of a bank, and turns one off and on' do
      sources.prioritize(:wikimedia, 5)
      expect(PhotoFinder.banks.first.key).to eq(:wikimedia)
      sources.off(:pixabay)
      expect(PhotoFinder::Banks.groups('cup').flatten.map(&:key)).not_to include(:pixabay)
      sources.on(:pixabay)
      expect(PhotoFinder::Banks.groups('cup').flatten.map(&:key)).to include(:pixabay)
      expect { sources.off(:nobody) }.to raise_error(ArgumentError, 'no source nobody')
    end

    it 'turns a source off, and does without one that is not ready or was taken away' do
      library.rows = [own(7)]
      sources.register(:mine, library, priority: 10)
      sources.off(:mine)
      expect(find.about['bank']).to eq('pixabay')
      sources.on(:mine)
      library.ready = false
      expect(find.about['bank']).to eq('pixabay')
      library.ready = true
      expect(find.about['source']).to eq('mine')
      sources.unregister(:mine)
      expect(find.about['bank']).to eq('pixabay')
    end

    it 'gathers as many good photos as are wanted before it chooses' do
      library.rows = [own(7)]
      sources.register(:mine, library, priority: 10)
      sources.enough = 2
      about = find.about

      expect([about, *about['spares']].map { _1['bank'] }).to contain_exactly('mine', 'pixabay')
      answers(pixabay, hits)
      expect(find('cup of coffee', min_width: 1201).about['source']).to eq('mine')
    end

    it 'asks all at once when it is told to, and takes the best' do
      library.rows = [own(7, about: 'coffee')]
      sources.register(:mine, library, priority: 10)
      sources.together = true

      expect(find.about['bank']).to eq('pixabay')
      expect(library.asked.size).to eq(1)
    end

    it 'takes a class and a block, and no name of a bank' do
      sources.register(:block) { |ask| [{ id: 1, about: ask.words, licence: 'cc0' }] }
      sources.register(:klass, Class.new(PhotoFinder::Source), priority: 1)

      expect(sources.map(&:key)).to eq(%i[klass block])
      expect(sources[:block].photos('cup', PhotoFinder::Task.new({ see: 'cup' }))).to eq([]) # no size and no file to tell it
      expect { sources.register(:pixabay, library) }.to raise_error(ArgumentError, /is a bank/)
      expect { sources.register(:odd, Object.new) }.to raise_error(ArgumentError, /search/)
      expect { sources.register('A b', library) }.to raise_error(ArgumentError, /small letters/)
    end

    it 'is among the states, and not among the keys' do
      sources.register(:mine, library, title: 'My photos')

      expect(PhotoFinder.states).to include(include(key: :mine, title: 'My photos', state: 'on', needs: []))
      expect(PhotoFinder::Keys.named.map(&:key)).not_to include(:mine)
    end
  end

  it 'tells the source what is wanted' do
    sources.register(:mine, library, priority: 10, within: 3)
    find('cup of coffee', neighbours: ['mug'], shape: 'wide', min_width: 1000, country: 'ukraine', must_show: 'person', ident: 'hall/cup')
    first = library.asked.first

    expect(first.to_h).to include(words: 'cup of coffee', phrases: ['cup of coffee', 'mug'], shape: 'wide', min_width: 1000, country: 'ukraine', person: true, seconds: 3)
    expect(first.task.ident).to eq('hall/cup')
    expect(library.asked.map { [_1.words, _1.country] }).to include(%w[mug ukraine], ['cup of coffee', nil])
    find(not: ['people'])
    expect(library.asked.last.person).to be(false)
  end

  describe 'what is asked of its photos' do
    before { sources.register(:mine, library, priority: 10, checked: true) }

    it 'refuses a small one, a licence that is not free, an unwanted word, and says why' do
      library.rows = [own(1, width: 500, height: 330), own(2, licence: 'all rights reserved'), own(3, about: 'cup of coffee, jug'), own(4, licence: 'our own')]

      expect(find(not: ['jug']).about['id']).to eq(4)
      expect(library.told).to contain_exactly([:refused, 1, 'of another size or shape'], [:refused, 2, 'its licence does not let it'],
                                              [:refused, 3, 'a word that is not wanted'], [:taken, 4, 'cup-of-coffee'])
    end

    it 'keeps to the country it tells' do
      library.rows = [own(1, country: 'poland'), own(2), own(3, country: 'ukraine', country_by: ['lviv'])]
      about = find(country: 'ukraine').about

      expect(about).to include('id' => 3, 'country_by' => ['lviv'], 'sure' => true, 'checked' => true)
      expect(library.told).to include([:refused, 1, 'another country is named'])
      library.rows = [own(2)]
      expect(find('cup of coffee', country: 'ukraine', min_width: 1201).about).to include('sure' => false, 'doubt' => 'no country is named')
    end

    it 'keeps to what it tells of people' do
      library.rows = [own(1, about: 'woman, cup of coffee', person: false), own(2, person: true)]
      expect(find(must_show: 'person').about['id']).to eq(2)
      library.rows = [own(1, person: true), own(3, person: false)]
      expect(find(not: ['person']).about['id']).to eq(3)
    end

    it 'does not let the model look when a person has, and lets it when the words do not fit' do
      eyes = Class.new do
        attr_reader :seen

        def words(_) = [1.0, 0.0]

        def picture(_)
          @seen = @seen.to_i + 1
          [0.2, 0.0]
        end
      end.new
      PhotoFinder.sight = eyes
      library.rows = [own(1)]

      expect(find.about).to include('id' => 1, 'sure' => true)
      expect(eyes.seen).to be_nil
      library.rows = [own(2, checked: false)]
      find('cup of coffee', min_width: 1201)
      expect(eyes.seen).to be_positive
    end

    it 'reads the size from the file when it is not told' do
      library.rows = [own(1).except(:width, :height)]
      expect(find.about).to include('id' => 1, 'width' => 1280)
    end
  end

  describe 'the hooks' do
    before { sources.register(:mine, library, priority: 10) }

    it 'takes the next one when it may not be taken, or nobody can say' do
      library.rows = [own(1), own(2)]
      library.gives = ->(photo) { photo.id == 2 }
      used = PhotoFinder::Used.new
      expect(PhotoFinder.find({ see: 'cup of coffee' }, used: used).about['id']).to eq(2)
      expect(used).not_to include('mine:1')
      library.gives = ->(_) { raise 'down' }
      expect(find('cup of coffee', min_width: 1201).about['bank']).to eq('pixabay')
    end

    it 'tells when a photo is not used after all, and comes back to the source for a spare' do
      library.rows = [own(1), own(2)]
      path = PhotoFinder.find({ see: 'cup of coffee', ident: 'cup' }, out: folder)
      first = path.about['id']
      asked = library.asked.size
      second = PhotoFinder.another(File.join(folder, 'cup.jpg'))

      expect([first, second.about['id']]).to contain_exactly(1, 2)
      expect(second.about['source']).to eq('mine')
      expect(library.asked.size).to eq(asked)
      expect(library.told.last(2)).to eq([[:taken, second.about['id'], 'cup'], [:released, first]])
    end

    it 'tells when it could not be written' do
      library.rows = [own(1)]
      File.write(File.join(folder, 'file'), '')
      expect { PhotoFinder.find({ see: 'cup of coffee', ident: 'cup' }, out: File.join(folder, 'file')) }.to raise_error(SystemCallError)
      expect(library.told.last).to eq([:released, 1])
    end

    it 'lets nobody give what it has banned, by the page or by the look' do
      look = PhotoFinder::Look.new(scene(5)).print
      answers(pixabay, hits(page: 'coffee, cup', look: 'coffee, cup', good: 'coffee, cup'))
      small('look', scene(5))
      %w[page look good].each { file(_1) }
      library.never = ['https://pixabay.com/photos/page/', { 'look' => look.to_s(16) }]

      expect(find.about['page']).to eq('https://pixabay.com/photos/good/')
      expect(PhotoFinder.candidates(see: 'cup of coffee').map(&:page)).not_to include('https://pixabay.com/photos/page/')
    end

    it 'gives the small copy of a candidate' do
      library.rows = [own(1)]
      library.define_singleton_method(:small) { |photo| "small #{photo.id}" }
      expect(PhotoFinder.small(PhotoFinder.candidates(see: 'cup of coffee').first)).to eq('small 1')
    end
  end

  describe 'a fault' do
    # Nobody waits for it, and nothing it said is written down.
    def goes_on
      result = find
      expect(result.about['bank']).to eq('pixabay')
      expect(result).not_to be_later
    end

    it 'is a line in the log without its text, and a rest; the search goes on' do
      calls = 0
      sources.register(:mine, priority: 10) { (calls += 1) && raise("key=secret-#{calls}") }
      goes_on
      find('cup of coffee', min_width: 1201)

      expect(calls).to eq(1)
      expect(log.string).to match(/mine: search: RuntimeError at sources_spec\.rb:\d+/).and not_include('secret')
      expect(PhotoFinder.states.find { _1[:key] == :mine }[:state]).to match(/resting until .* RuntimeError/)
    end

    it 'may be silence' do
      sources.register(:mine, priority: 10, within: 0.1) { sleep(5) }
      began = PhotoFinder.now
      goes_on
      expect(PhotoFinder.now - began).to be < 2
      expect(log.string).to include('mine: search: no answer in 0.1 s')
    end

    it 'may be an answer of another form, a method not written, or a limit of its own' do
      sources.register(:odd, priority: 12) { 'nothing' }
      sources.register(:bare, PhotoFinder::Source.new, priority: 11)
      sources.register(:mine, library, priority: 10, limits: [[1, 3600]])
      goes_on
      find('cup of coffee', min_width: 1201)
      expect(find('cup of coffee', min_width: 1202)).not_to be_later
      expect(library.asked.size).to eq(1)
    end

    it 'does not hide a gradient behind a time to come back' do
      PhotoFinder.config.banks = [:pixabay]
      answers(pixabay, hits)
      sources.register(:mine, priority: 10) { raise 'down' }
      expect(find).to be_placeholder.and not_be_later
    end

    it 'of one photo leaves the others' do
      library.rows = [nil, own(1, look: 'not hex'), own(2, body: 'no picture'), own(3)]
      sources.register(:mine, library, priority: 10)
      expect(find.about['id']).to eq(3)
      expect(log.string).to include('mine: a photo is not understood (ArgumentError)')
    end

    it 'of a file is no reason to come later' do
      library.rows = [own(1)]
      library.define_singleton_method(:file) { |_| raise IOError, 'secret' }
      sources.register(:mine, library, priority: 10)
      goes_on
      expect(log.string).to include('mine: file: IOError').and not_include('secret')
    end
  end

  it 'keeps the answers as long as it is told' do
    library.rows = [own(1)]
    sources.register(:mine, library, priority: 10, keep: 60)
    2.times { expect(find.about['id']).to eq(1) }
    expect(library.asked.size).to eq(1)
  end

  describe 'the check of a source' do
    it 'tells what is wrong' do
      library.rows = [own(1), own(2).except(:licence), own(3, about: ''), own(4, width: 900), own(5, lisence: 'cc0'), own(6, licence: 'cc-nd 4.0')]
      told = PhotoFinder.check_source(library, see: 'cup of coffee')

      expect(told[:faults]).to contain_exactly('photo 2: no licence', 'photo 2: its licence asks for a credit, and there is none', 'photo 3: nothing in about or tags',
                                               'photo 5: unknown lisence', 'photo 6: its licence asks for a credit, and there is none')
      expect(library.told).to be_empty
      expect(PhotoFinder.check_source(Object.new)[:faults]).to eq(['it has no search(ask)'])
      expect(PhotoFinder.check_source(PhotoFinder::Source)[:faults]).to include(/NotImplementedError/)
      expect(PhotoFinder.check_source(->(_) { [] })[:faults]).to include(/found nothing for "cup"/)
    end

    it 'compares the size told with that of the file' do
      library.rows = [own(4, width: 900)]
      expect(PhotoFinder.check_source(library)[:faults]).to eq(['photo 1: told 900x853, the file is 1280x853'])
    end
  end

  # The classes of the guide, as they stand there.
  guide = File.read(File.expand_path('../docs/custom_sources.md', __dir__))
  examples = Module.new
  guide.scan(/^```ruby\n(.*?)^```$/m).flatten.grep(/^class /).each { examples.module_eval(_1) }

  describe 'the folder of the guide' do
    before do
      File.binwrite(File.join(folder, 'cup.jpg'), jpeg)
      File.write(File.join(folder, 'cup.yml'), "about: cup of coffee\nlicence: cc0\nauthor: Ann\n")
    end

    it_behaves_like 'a source of photos', see: 'cup of coffee' do
      let(:source) { examples::FolderSource.new(folder) }
    end

    it 'comes before the banks' do
      sources.register(:folder, examples::FolderSource.new(folder), priority: 10, checked: true)
      expect(find.about).to include('source' => 'folder', 'author' => 'Ann', 'sure' => true)
    end
  end

  describe 'the API of the guide' do
    let(:base) { 'https://photos.site.local/api' }
    let(:headers) { { 'Authorization' => 'Bearer secret' } }

    before do
      row = { id: 5, page: 'https://photos.site.local/5', width: 1280, height: 853, title: 'cup of coffee', tags: ['mug'], author: 'Ann', licence: 'our own', people: false }
      stub_request(:get, %r{\A#{base}/photos\?}).with(headers: headers).to_return(body: [row].to_json)
      stub_request(:get, %r{\A#{base}/photos/5/(file|preview)\z}).with(headers: headers).to_return(body: jpeg(1280, 853))
      stub_request(:put, "#{base}/photos/5/use?by=cup-of-coffee").with(headers: headers)
      stub_request(:any, %r{\A#{base}/photos/5/use(\?by=check)?\z}).with(headers: headers)
    end

    it_behaves_like 'a source of photos', see: 'cup of coffee' do
      let(:source) { examples::ApiSource.new(base, key: 'secret') }
    end

    it 'takes a photo, or leaves it to another, and tells its key to nobody' do
      sources.register(:api, examples::ApiSource.new(base, key: 'secret'), priority: 10)
      about = find.about
      expect(about).to include('source' => 'api', 'id' => 5, 'licence' => 'our own')
      expect(about.to_s + log.string).not_to include('secret')
      stub_request(:put, "#{base}/photos/5/use?by=cup-of-coffee").to_return(status: 409)
      expect(find('cup of coffee', min_width: 1201).about['bank']).to eq('pixabay')
    end

    it 'is not there without its key' do
      sources.register(:api, examples::ApiSource.new(base, key: nil), priority: 10)
      expect(find.about['bank']).to eq('pixabay')
      expect(WebMock).not_to have_requested(:any, /photos\.site\.local/)
    end
  end
end
