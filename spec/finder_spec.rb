# frozen_string_literal: true

RSpec.describe PhotoFinder::Finder do
  let(:commons) { /commons\.wikimedia\.org/ }

  before do
    keys(PIXABAY_API_KEY: 'pixa-secret')
    answers(commons, {})
  end

  def find(see = 'cup of coffee', **) = PhotoFinder.find({ see: see, ** })

  def commons_page(title)
    info = { url: 'https://upload.wikimedia.org/1.jpg', width: 3000, height: 2000, descriptionurl: 'https://commons.wikimedia.org/1', extmetadata: { LicenseShortName: { value: 'CC0' } } }
    { query: { pages: { '1' => { title: "File:#{title}.jpg", imageinfo: [info] } } } }
  end

  def commons_file = stub_request(:get, 'https://upload.wikimedia.org/1.jpg').to_return(body: jpeg(3000, 2000))

  it 'gives the file as the bank gave it, with all that is told of it' do
    answers(pixabay, hits(jug: 'coffee, jug', cup: 'coffee, cup', table: 'cup, coffee, table'))
    file('cup')
    result = find

    expect([result.body, result.extension, result.placeholder?]).to eq([jpeg(1280, 853), 'jpg', false])
    expect(result.about).to include('bank' => 'pixabay', 'page' => 'https://pixabay.com/photos/cup/', 'author' => 'cup', 'licence' => 'pixabay', 'width' => 1280, 'height' => 853,
                                    'bytes' => result.body.bytesize, 'score' => 0.95, 'task' => { 'see' => 'cup of coffee', 'ident' => 'cup-of-coffee' }, 'words' => 'cup of coffee')
    expect(result.spares.map { _1['page'] }).to eq(['https://pixabay.com/photos/table/'])
    expect(result.about).not_to have_key('credit')
    expect(result.about.to_s).not_to include('secret')
  end

  it 'refuses what shows another thing, an unwanted or an excluded one, and what was used' do
    answers(pixabay, hits(tea: 'tea, cup', jug: 'coffee, cup, jug', flag: 'coffee, cup, flags', used: 'coffee, cup'))
    PhotoFinder.config.exclude = ['flag']
    result = find(not: ['jug'], avoid: ['https://pixabay.com/photos/used/'])

    expect(result.about).to include('placeholder' => true, 'reason' => 'nothing shows it: cup of coffee', 'width' => 1200, 'height' => 800)
    expect(WebMock).not_to have_requested(:get, %r{pixabay\.com/get})
  end

  it 'looks for the neighbours when the thing itself is not found' do
    answers(pixabay, hits(espresso: 'espresso, cup'))
    file('espresso')

    expect(find('mug of cocoa', neighbours: ['espresso cup']).about['page']).to eq('https://pixabay.com/photos/espresso/')
  end

  it 'gives way to the next candidate when a file is no good' do
    answers(pixabay, hits(broken: 'coffee, cup', small: 'coffee, cup', page: 'coffee, cup', gone: 'coffee, cup', inside: 'coffee, cup', tall: 'coffee, cup', good: 'coffee, cup'))
    file('broken', jpeg(1280, 853)[0..-20])
    file('small', jpeg(640, 420))
    file('page', '<html>')
    file('gone', '', status: 404)
    file('inside', '', status: 302, headers: { 'Location' => 'https://10.0.0.1/1.jpg' })
    file('tall', jpeg(1100, 1300))
    file('good')
    PhotoFinder.config.resolver = ->(host) { [host == '10.0.0.1' ? host : '93.184.215.14'] }

    expect(find.about['page']).to eq('https://pixabay.com/photos/good/')
    file('good', '', status: 404)
    expect(find.about).to include('placeholder' => true, 'reason' => %r{broken/: a broken file.*small/: a file of 640x420, too small.*page/: not a picture.*gone/: pixabay\.com: 404.*inside/: a private address})
  end

  it 'lets the application look at a file' do
    answers(pixabay, hits(cup: 'coffee, cup'))
    file('cup')
    PhotoFinder.config.check = ->(body, extension) { !(body && extension == 'jpg') }

    expect(find.about['reason']).to include('refused by the check')
  end

  it 'works without a key: the banks without one, and the gradient' do
    keys
    answers(commons, commons_page('Coffee cup'))
    commons_file
    expect(find.about).to include('bank' => 'wikimedia', 'licence' => 'cc0')

    PhotoFinder.config.banks = %i[pixabay openverse]
    result = find('green cup of coffee', shape: 'tall', min_width: 600, min_height: 1000, colours: ['#336699'])
    expect(result).to have_attributes(extension: 'png', placeholder?: true, later?: true)
    expect(result.about).to include('width' => 600, 'height' => 1000, 'reason' => 'no bank is on')
    expect(PhotoFinder::Picture.read(result.body)).to be_whole
  end

  [[{ status: 401 }, /refused: is its key right/, 3600], [{ status: 429, headers: { 'Retry-After' => '900' } }, /429/, 900], [{ status: 503 }, /503/, 300]].each do |answer, message, seconds|
    it "lets a bank that said #{answer[:status]} rest and goes on with the others" do
      answers(commons, commons_page('Coffee cup'))
      commons_file
      search = stub_request(:get, pixabay).to_return(**answer)

      expect(find.about['bank']).to eq('wikimedia')
      expect(find('cups of coffee').about['bank']).to eq('wikimedia')
      expect(search).to have_been_requested.once
      expect(PhotoFinder::Rests.rest(:pixabay)['till']).to be_within(5).of(Time.now.to_i + seconds)
      expect(PhotoFinder::Rests.last(:pixabay)).to match(message)
    end
  end

  it 'tells of a gradient why, and that it is worth asking again, but no key' do
    stub_request(:get, pixabay).to_timeout
    stub_request(:get, commons).to_return(status: 500)
    result = find

    expect(result).to have_attributes(placeholder?: true, later?: true)
    expect(result.about['reason']).to include('pixabay: Net::OpenTimeout; wikimedia: 500')
    expect(result.about.to_s).not_to include('secret')
  end

  it 'takes an answer of another form for a fault of the bank' do
    answers(pixabay, { error: 'pixa-secret' })

    expect(find.about['reason']).to include('pixabay: the answer is not understood (KeyError)')
    expect(PhotoFinder::Rests.last(:pixabay)).not_to include('secret')
  end

  it 'does not wait for a slow bank' do
    PhotoFinder.config.within = 0.3
    allow(PhotoFinder::Banks[:pixabay]).to receive(:found) { sleep(2) && [] }
    answers(commons, commons_page('Coffee cup'))
    commons_file
    began = PhotoFinder.now

    expect(find.about['bank']).to eq('wikimedia')
    expect(PhotoFinder.now - began).to be < 1.5
    expect(PhotoFinder::Rests.rest(:pixabay)).to include('why' => 'slow')
  end

  describe 'the limits' do
    let(:openverse) { %r{api\.openverse\.org/v1/images} }

    before do
      keys(PIXABAY_API_KEY: 'pixa-secret', OPENVERSE_CLIENT_ID: 'id', OPENVERSE_CLIENT_SECRET: 'secret')
      PhotoFinder.config.banks = %i[pixabay openverse]
      stub_request(:post, %r{auth_tokens/token}).to_return(body: { access_token: 'token', expires_in: 40_000 }.to_json)
      row = { url: 'https://files.test/1', width: 3000, height: 2000, license: 'cc0', title: 'cup of coffee on a table of wood', foreign_landing_url: 'https://files.test/page' }
      answers(openverse, { results: [row] })
      stub_request(:get, 'https://files.test/1').to_return(body: jpeg(3000, 2000))
      answers(pixabay, hits(cup: 'coffee, cup, table, wood'))
      file('cup')
    end

    it 'passes by a bank without room, and the next one gives the photo' do
      PhotoFinder.config.limits = { pixabay: [[1, 86_400]] }
      banks = Array.new(4) { |i| find("cup of coffee on table #{i}").about['bank'] }

      expect(banks.tally).to eq('pixabay' => 1, 'openverse' => 3)
      expect(WebMock).to have_requested(:get, pixabay).once
    end

    it 'spreads the load of many tasks over the banks, and asks one for a photo' do
      asked = Hash.new(0)
      40.times { |i| asked[find(min_width: 1000 + i).about['bank']] += 1 }

      expect(asked).to match('pixabay' => be_between(15, 25), 'openverse' => be_between(15, 25))
      expect(WebMock).to have_requested(:get, pixabay).times(asked['pixabay'])
      expect(WebMock).to have_requested(:get, openverse).times(asked['openverse'])
    end

    it 'says of a gradient that there was no room, or that nothing shows it' do
      PhotoFinder.config.limits = { pixabay: [[1, 86_400]], openverse: [[3, 86_400]] }
      expect(find('dragon')).to have_attributes(later?: false, wait: nil, about: include('reason' => 'nothing shows it: dragon'))

      result = find('white dragon')
      expect(result).to have_attributes(placeholder?: true, later?: true, wait: be_between(1, 100_000))
      expect(result.about['reason']).to match(/no room at the banks in the time given: pixabay: over its limit, room in \d+ s/)
    end

    it 'waits when told, and is told how long' do
      PhotoFinder.config.limits = { pixabay: [[1, 2]], openverse: [[2, 86_400]] }
      waits = []
      2.times { find("cup of coffee on table #{_1}") }
      result = PhotoFinder.find({ see: 'cup of coffee on wood' }, patience: 9) { waits << _1 }

      expect(result.about['bank']).to eq('pixabay')
      expect(waits).to all(be_between(1, 4))
      expect(waits).not_to be_empty
    end

    it 'never lets through more than the limit in any window' do
      now = Time.at(1_800_000_000)
      allow(Time).to receive(:now) { now }
      passed = Array.new(400) do
        now += 0.25
        now.to_f unless PhotoFinder::Rests.full(:some, [[20, 10]])
      end.compact

      expect(passed.size).to be > 150
      expect(passed.map { |one| passed.count { _1.between?(one, one + 9.9) } }.max).to be <= 20
      expect(PhotoFinder::Rests.room(:some, [[20, 10]])).to be_between(0, 0.3)
      expect(PhotoFinder::Rests.room(:other, [[20, 10]])).to eq(1)
    end
  end

  it 'keeps within the limit of a bank' do
    PhotoFinder.config.limits = { pixabay: [[3, 86_400]] }
    answers(pixabay, hits(one: 'river'))
    results = Array.new(3) { find("river #{_1}") }

    expect(WebMock).to have_requested(:get, pixabay).twice
    expect(results.last.about['reason']).to include('over its limit')
    expect(results.last).to have_attributes(later?: true, wait: be_between(1, 100_000))
    expect { PhotoFinder.candidates(see: 'river') }.to raise_error(PhotoFinder::Busy) { |e| expect(e.wait).to be_between(1, 100_000) }
  end

  it 'lets in a photo that needs a credit only when told, with what must be said' do
    PhotoFinder.config.banks = [:nasa]
    answers(/images-api\.nasa\.gov/, { collection: { items: [{ data: [{ nasa_id: 'x', title: 'Moon' }], links: [{ href: 'https://files.test/moon', width: 1920, height: 1280 }] }] } })
    stub_request(:get, 'https://files.test/moon').to_return(body: jpeg(1920, 1280))

    expect(find('moon')).to be_placeholder
    expect(WebMock).not_to have_requested(:get, /nasa/)
    expect(find('moon', credit: true).about).to include('bank' => 'nasa', 'credit' => 'NASA')
  end

  it 'goes on without its store and without the store of keys' do
    failing = Class.new { %i[read write increment delete].each { |name| define_method(name) { |*, **| raise 'down' } } }.new
    keys
    ENV['PIXABAY_API_KEY'] = 'pixa-secret'
    PhotoFinder.configure { |config| config.store = config.key_store = failing }
    answers(pixabay, hits(cup: 'coffee, cup'))
    file('cup')

    expect(find.about['bank']).to eq('pixabay')
  end

  it 'gives the candidates without a file of any, or says that the banks do not answer' do
    answers(pixabay, hits(table: 'table, wood, tea, plate, spoon, milk, coffee, cup', jug: 'jug', cup: 'coffee, cup'))
    photos = PhotoFinder.candidates(see: 'cup of coffee')

    expect(photos.map { [_1.page, _1.score] }).to eq([['https://pixabay.com/photos/cup/', 0.95], ['https://pixabay.com/photos/table/', 0.94]])
    expect(photos.first.thumb).to eq('https://pixabay.com/get/cup_340.jpg')
    expect(PhotoFinder.candidates({ see: 'cup of coffee' }, count: 1).size).to eq(1)
    expect(WebMock).not_to have_requested(:get, %r{pixabay\.com/get})
    stub_request(:get, commons).to_return(status: 503)
    expect { PhotoFinder.candidates(see: 'dragon') }.to raise_error(PhotoFinder::Busy, /wikimedia: 503/)
    answers(commons, {})
    PhotoFinder.config.store = PhotoFinder::Store::Memory.new
    expect(PhotoFinder.candidates(see: 'dragon')).to eq([])
  end

  it 'gives no photo twice in one run' do
    answers(pixabay, hits(one: 'coffee, cup', two: 'coffee, cup'))
    %w[one two].each { file(_1) }
    taken = PhotoFinder::Taken.new

    expect(Array.new(3) { PhotoFinder.find({ see: 'cup of coffee' }, taken: taken).about['page'] }).to eq(['https://pixabay.com/photos/one/', 'https://pixabay.com/photos/two/', nil])
  end

  it 'tries the spares of the search before without a new one' do
    answers(pixabay, hits(one: 'coffee, cup', two: 'coffee, cup'))
    %w[one two].each { file(_1) }
    first = find
    second = PhotoFinder.find({ see: 'cup of coffee', avoid: [first.about['page']] }, spares: first.spares)

    expect(second.about['page']).to eq('https://pixabay.com/photos/two/')
    expect(WebMock).to have_requested(:get, pixabay).once
  end

  it 'prefers a sure photo of a neighbour to a doubtful one of the thing' do
    answers(pixabay, hits(boots: 'boots, rubber, yellow, baby', shoes: 'shoe, rubber, yellow'))
    %w[boots shoes].each { file(_1) }

    expect(find('yellow rubber boots', neighbours: ['yellow rubber shoes']).about['page']).to eq('https://pixabay.com/photos/shoes/')
    expect(find('yellow rubber boots').about['page']).to eq('https://pixabay.com/photos/boots/')
  end

  it 'gives another photo instead of one, and leaves the last when there is no other' do
    answers(pixabay, hits(one: 'coffee, cup', two: 'coffee, cup'))
    %w[one two].each { file(_1) }
    path = PhotoFinder.find({ see: 'cup of coffee', ident: 'hall/cup' }).write(folder)
    pages = [path, path.sub('.jpg', '.yml')].map { |one| PhotoFinder.another(one).about['page'] }

    expect(pages).to eq(['https://pixabay.com/photos/two/', nil])
    expect(YAML.safe_load_file(File.join(folder, 'hall/cup.yml'))).to include('file' => 'cup.jpg', 'page' => 'https://pixabay.com/photos/two/')
    expect(PhotoFinder.another(find).about['page']).to eq('https://pixabay.com/photos/two/')
    expect { PhotoFinder.another(File.join(folder, 'none.jpg')) }.to raise_error(PhotoFinder::Error, /ENOENT/)
  end

  it 'looks first at what the application has already' do
    path = File.join(folder, 'cup.jpg')
    File.binwrite(path, jpeg)
    PhotoFinder.config.library = lambda do |task|
      [{ 'path' => "#{path}.jug", 'about' => 'jug' }, { 'path' => path, 'about' => task.see, 'licence' => 'cc0' }]
    end

    expect(find.about).to include('path' => path, 'licence' => 'cc0')
    expect(WebMock).not_to have_requested(:get, pixabay)
    PhotoFinder.config.library = ->(_) { raise 'down' }
    expect(find).to be_placeholder
  end
end
