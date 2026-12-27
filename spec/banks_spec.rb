# frozen_string_literal: true

# The answers are cut from what the banks really gave; those of Openverse and Europeana are made up by their documentation.
RSpec.describe PhotoFinder::Banks do
  let(:all_keys) { { PIXABAY_API_KEY: 'pixa-secret', OPENVERSE_CLIENT_ID: 'open-id', OPENVERSE_CLIENT_SECRET: 'open-secret', SMITHSONIAN_API_KEY: 'smith-secret', EUROPEANA_API_KEY: 'euro-secret' } }

  before { keys(**all_keys) }

  # The only one it has.
  def photo(key, words = 'flowers', **more)
    photos = described_class[key].photos(words, PhotoFinder::Task.new({ see: words, **more }))
    expect(photos.size).to eq(1)
    photos.first
  end

  def told(photo) = photo.to_h.slice(:bank, :width, :height, :author, :licence, :page)

  def files = stub_request(:get, %r{\Ahttps://files\.test/}).to_return(body: jpeg)

  it 'tells of each what one needs to use it' do
    expect(PhotoFinder.banks.map(&:key)).to eq(described_class::ORDER)
    PhotoFinder.banks.each do |bank|
      expect([bank.title, bank.licence, bank.terms_url, bank.base_url]).to all(be_a(String)), bank.key.to_s
      expect(bank.good_for - [:common, *PhotoFinder::Words::SUBJECTS.keys]).to eq([])
      expect([bank.register_url, bank.key_url]).to all(start_with('https://')) if bank.env.any?
    end
  end

  it 'asks the museums, NASA and GBIF only for what they have' do
    asked = ->(words, kind = 'photo') { described_class.groups(words, kind: kind).map { |banks| banks.map(&:key) } }

    expect(asked.call('cup of coffee')).to eq([%i[pixabay openverse], %i[wikimedia]])
    expect(asked.call('antique vase').first(2)).to eq([%i[cleveland met rijksmuseum smk smithsonian europeana wellcome], %i[pixabay openverse]])
    expect(asked.call('planet Earth').first).to eq(%i[smithsonian nasa])
    expect(asked.call('mushrooms in a forest').first(2)).to eq([%i[pixabay openverse], %i[smithsonian gbif]])
    expect(asked.call('silhouette of a wolf').first.first).to eq(:phylopic)
    expect(asked.call('sunflowers', 'art').first.first).to eq(:cleveland)
  end

  it 'needs a key only where the bank does, and the order of the settings' do
    keys
    expect(described_class.groups('cup').flatten.map(&:key)).to eq(%i[wikimedia])
    ENV['PIXABAY_API_KEY'] = 'pixa-secret'
    expect(described_class.groups('cup').flatten.map(&:key)).to eq(%i[pixabay wikimedia])
    PhotoFinder.config.banks = %i[openverse nasa]
    expect(described_class[:wikimedia].off).to eq('off')
    expect(described_class[:openverse].off).to eq('no key')
    expect(PhotoFinder.banks.first(2).map(&:key)).to eq(%i[openverse nasa])
  end

  it 'tells the state of each without a value of a key' do
    keys(PIXABAY_API_KEY: 'pixa-secret')
    PhotoFinder.config.banks -= [:met]
    stub_request(:get, pixabay).to_return(status: 429)
    expect { photo(:pixabay) }.to raise_error(PhotoFinder::Busy)
    states = PhotoFinder.states.to_h { [_1[:key], _1] }

    expect(states[:pixabay]).to include(title: 'Pixabay', state: /resting until .* UTC, 429/, needs: ['PIXABAY_API_KEY'], missing: [], last: /429/)
    expect(states[:openverse]).to include(state: 'no key', missing: %w[OPENVERSE_CLIENT_ID OPENVERSE_CLIENT_SECRET])
    expect([states[:met][:state], states[:nasa][:state]]).to eq(%w[off on])
    expect(states.to_s).not_to include('secret')
  end

  it 'reads Pixabay, with the size of the file and not of the original' do
    answers(pixabay, hits(eve: 'flowers, field'))

    expect(told(photo(:pixabay))).to eq(bank: 'pixabay', width: 1280, height: 853, author: 'eve', licence: 'pixabay', page: 'https://pixabay.com/photos/eve/')
    expect(WebMock).to have_requested(:get, pixabay).with(query: hash_including('key' => 'pixa-secret', 'orientation' => 'horizontal', 'safesearch' => 'true'))
  end

  it 'reads Openverse with one token for many searches, another key — another token' do
    described_class[:openverse].instance_variable_set(:@token, nil)
    token = stub_request(:post, 'https://api.openverse.org/v1/auth_tokens/token/')
            .with(body: { grant_type: 'client_credentials', client_id: 'open-id', client_secret: 'open-secret' })
            .to_return(body: { access_token: 'abc', expires_in: 36_000 }.to_json)
    answers(%r{api\.openverse\.org/v1/images/}, { results: [{ title: 'Flowers', tags: [{ name: 'rose' }], license: 'by', license_version: '4.0', width: 3000, height: 2000, creator: 'Eve',
                                                              url: 'https://files.test/1', foreign_landing_url: 'https://img.test/eve' }] })

    one = photo(:openverse, credit: true)
    expect(told(one)).to eq(bank: 'openverse', width: 3000, height: 2000, author: 'Eve', licence: 'cc-by 4.0', page: 'https://img.test/eve')
    expect(one).to have_attributes(credit: 'Eve, CC BY 4.0, https://img.test/eve', about: 'Flowers, rose')
    photo(:openverse, 'roses')
    expect(token).to have_been_requested.once
    expect(WebMock).to have_requested(:get, /openverse/).with(query: hash_including('license' => 'cc0,pdm'), headers: { 'Authorization' => 'Bearer abc' })
    keys(**all_keys, OPENVERSE_CLIENT_ID: 'other')
    expect { photo(:openverse, 'tulips') }.to raise_error(PhotoFinder::Error, 'openverse: 404')
  end

  it 'asks Openverse for another token once when the one it has is not taken, and only then calls the key wrong' do
    bank = described_class[:openverse]
    bank.instance_variable_set(:@token, nil)
    token = stub_request(:post, 'https://api.openverse.org/v1/auth_tokens/token/')
            .to_return(*%w[old new].map { |one| { body: { access_token: one, expires_in: 36_000 }.to_json } })
    images = %r{api\.openverse\.org/v1/images/}
    stub_request(:get, images).with(headers: { 'Authorization' => 'Bearer old' }).to_return(status: 401)
    taken = stub_request(:get, images).with(headers: { 'Authorization' => 'Bearer new' }).to_return(body: { results: [] }.to_json)
    search = ->(words) { bank.photos(words, PhotoFinder::Task.new(see: words)) }

    expect(search.call('flowers')).to eq([])
    expect(bank.state[:state]).to eq('on')
    taken.to_return(status: 401)
    expect { search.call('roses') }.to raise_error(PhotoFinder::Bank::KeyRefused, /401, refused: is its key right/)
    expect(token).to have_been_requested.times(3)
  end

  it 'does not blame the key when a guard before the bank lets no program in, and asks no more for an hour' do
    described_class[:openverse].instance_variable_set(:@token, nil)
    guard = stub_request(:post, 'https://api.openverse.org/v1/auth_tokens/token/')
            .to_return(status: 403, headers: { 'cf-mitigated' => 'challenge' }, body: '<title>Just a moment...</title>')

    expect(described_class[:openverse].check).to eq(:no_answer)
    PhotoFinder::Rests.forget!(:openverse)
    expect { photo(:openverse) }.to raise_error(PhotoFinder::Busy, /a guard before the bank .* the key was not looked at/)
    expect(PhotoFinder::Rests.rest(:openverse)['till']).to be_within(5).of(Time.now.to_i + 3600)
    expect { photo(:openverse, 'roses') }.to raise_error(PhotoFinder::Busy, /rests until/)
    expect(guard).to have_been_requested.twice
  end

  it 'asks Wikimedia Commons one request at a time, and those who waited not at all when it said to rest' do
    lock = Mutex.new
    now = most = 0
    commons = stub_request(:get, /commons\.wikimedia\.org/).to_return do
      lock.synchronize { most = [most, now += 1].max }
      sleep(0.1)
      lock.synchronize { now -= 1 }
      { body: { query: { pages: {} } }.to_json }
    end
    bank = described_class[:wikimedia]
    search = -> { %w[cup pot jug].map { |words| Thread.new { described_class.together([bank]) { _1.photos(words, PhotoFinder::Task.new(see: words)) }.first } }.map(&:value) }

    expect(search.call.map(&:value)).to eq([[], [], []])
    expect(most).to eq(1)

    WebMock.reset_executed_requests!
    PhotoFinder.config.store = PhotoFinder::Store::Memory.new
    commons.to_return do
      sleep(0.1)
      { status: 429, headers: { 'Retry-After' => '400' } }
    end
    expect(search.call.map { _1.error.message }).to all(include('429'))
    expect(commons).to have_been_requested.once
  end

  it 'keeps to the small limit of Wikimedia Commons while the application does not say how to reach it' do
    bank = described_class[:wikimedia]
    expect(bank.limits).to eq([[200, 60]])
    PhotoFinder.config.user_agent = 'my-app/1.0'
    expect(bank.limits).to eq([[10, 60]])
    keys(WIKIMEDIA_CONTACT: 'https://site.test/about')
    expect(bank.limits).to eq([[200, 60]])
  end

  it 'reads Wikimedia Commons' do
    base = 'https://upload.wikimedia.org/wikipedia/commons'
    page = { title: 'File:Red_flowers.jpg', imageinfo: [{ url: "#{base}/a/ab/F.jpg", thumburl: "#{base}/thumb/a/ab/F.jpg/1920px-F.jpg?utm_source=x", thumbwidth: 1920, thumbheight: 1280,
                                                          width: 3000, height: 2000, descriptionurl: 'https://commons.wikimedia.org/wiki/File:F.jpg',
                                                          extmetadata: { LicenseShortName: { value: 'CC BY-SA 3.0' }, Artist: { value: '<a href="x">Ann &amp; Co</a>' } } }] }
    answers(/commons\.wikimedia\.org/, { query: { pages: { '1' => page } } })

    expect(photo(:wikimedia)).to have_attributes(url: "#{base}/thumb/a/ab/F.jpg/1920px-F.jpg", width: 1920, height: 1280, licence: 'cc-by-sa 3.0', author: 'Ann & Co', about: /Red flowers/,
                                                 credit: 'Ann & Co, CC BY-SA 3.0, https://commons.wikimedia.org/wiki/File:F.jpg')
    answers(/commons\.wikimedia\.org/, { error: { code: 'maxlag' } })
    expect { photo(:wikimedia, 'roses') }.to raise_error(PhotoFinder::Busy, /maxlag/)
  end

  it 'reads the museums: only what is in the public domain' do
    files
    answers(/clevelandart/, { data: [{ share_license_status: 'CC0', title: 'Spring Flowers', url: 'https://clevelandart.org/art/1953.155', creators: [{ description: 'Claude Monet' }],
                                       images: { web: { url: 'https://files.test/web' }, print: { url: 'https://files.test/print', width: '2589', height: '3400' } } },
                                     { share_license_status: 'Copyrighted', images: { web: { url: 'https://files.test/web' } } }] })
    expect(told(photo(:cleveland))).to eq(bank: 'cleveland', width: 2589, height: 3400, author: 'Claude Monet', licence: 'cc0', page: 'https://clevelandart.org/art/1953.155')

    answers(%r{metmuseum\.org/public/collection/v1\.1/search}, { objectIDs: [1, 2] })
    answers(%r{metmuseum\.org/public/collection/v1/objects/1}, { isPublicDomain: false, primaryImage: 'https://files.test/1' })
    answers(%r{metmuseum\.org/public/collection/v1/objects/2}, { isPublicDomain: true, primaryImage: 'https://files.test/2', title: 'Sunflowers', artistDisplayName: 'Vincent van Gogh',
                                                                 objectURL: 'https://img.test/2', tags: [{ term: 'Still Life' }] })
    expect(photo(:met)).to have_attributes(width: 1500, height: 1000, licence: 'cc0', author: 'Vincent van Gogh', about: /Sunflowers.*Still Life/) # the size is by the file

    answers(/api\.smk\.dk/, { items: [{ public_domain: true, rights: 'https://creativecommons.org/publicdomain/mark/1.0/', image_iiif_id: 'https://files.test/s', image_width: 2484, image_height: 2826,
                                        artist: ['Hermania Neergaard'], frontend_url: 'https://img.test/s', titles: [{ title: 'Basket of Flowers' }] }] })
    expect(photo(:smk)).to have_attributes(licence: 'pdm', url: 'https://files.test/s/full/!2000,/0/default.jpg')
  end

  it 'reads the Rijksmuseum: from the object to its picture' do
    right = { classified_as: [{ id: 'https://creativecommons.org/publicdomain/mark/1.0/' }] }
    answers(%r{rijksmuseum\.nl/search/collection}, { orderedItems: [{ id: 'https://id.rijksmuseum.nl/2001' }] })
    answers('https://data.rijksmuseum.nl/2001', { shows: [{ id: 'https://id.rijksmuseum.nl/2021' }], identified_by: [{ type: 'Name', content: 'Still Life with Flowers' }],
                                                  produced_by: { part: [{ referred_to_by: [{ content: 'painter: Balthasar van der Ast (signed by artist)' }] }] } })
    answers('https://data.rijksmuseum.nl/2021', { subject_to: [right], digitally_shown_by: [{ id: 'https://id.rijksmuseum.nl/5001' }] })
    answers('https://data.rijksmuseum.nl/5001', { access_point: [{ id: 'https://iiif.micr.io/abc/full/max/0/default.jpg' }] })
    answers('https://iiif.micr.io/abc/info.json', { width: 6012, height: 3321 })

    expect(told(photo(:rijksmuseum))).to eq(bank: 'rijksmuseum', width: 6012, height: 3321, author: 'Balthasar van der Ast', licence: 'pdm', page: 'https://id.rijksmuseum.nl/2001')
  end

  it 'reads Smithsonian with its key in a header' do
    media = { type: 'Images', idsId: 'X-1', guid: 'https://img.test/x', usage: { access: 'CC0' }, resources: [{ label: 'High-resolution JPEG', width: 7037, height: 4344 }] }
    free = { title: 'Flower farm', content: { indexedStructured: { place: ['Oregon', 'United States'] }, descriptiveNonRepeating: { data_source: 'Smithsonian Libraries', online_media: { media: [media] } } } }
    other = { title: 'Not free', content: { descriptiveNonRepeating: { online_media: { media: [media.merge(usage: { access: 'Usage conditions apply' })] } } } }
    answers(/api\.si\.edu/, { response: { rows: [free, other] } })

    expect(photo(:smithsonian).place).to eq('Oregon, United States')
    expect(told(photo(:smithsonian))).to eq(bank: 'smithsonian', width: 7037, height: 4344, author: 'Smithsonian Libraries', licence: 'cc0', page: 'https://img.test/x')
    expect(WebMock).to have_requested(:get, /api\.si\.edu/).with(headers: { 'X-Api-Key' => 'smith-secret' })
  end

  it 'reads Europeana and Wellcome by the rights of each' do
    files
    answers(/api\.europeana\.eu/, { items: [{ id: '/1/a', title: ['Flowers'], rights: ['http://creativecommons.org/publicdomain/zero/1.0/'], edmPlaceLabelLangAware: { en: ['Kyiv'] }, edmIsShownBy: ['http://files.test/e'], dataProvider: ['A museum'] }] })
    expect(photo(:europeana).place).to eq('Kyiv')
    expect(told(photo(:europeana))).to eq(bank: 'europeana', width: 1500, height: 1000, author: 'A museum', licence: 'cc0', page: 'https://www.europeana.eu/item/1/a')

    place = { url: 'https://files.test/w/info.json', credit: 'Wellcome Collection', license: { id: 'cc-by' }, locationType: { id: 'iiif-image' } }
    answers(/wellcomecollection/, { results: [{ id: 'v', source: { id: 'k', title: 'Anemone flowers' }, locations: [place] }] })
    expect(photo(:wellcome, credit: true)).to have_attributes(licence: 'cc-by 4.0', url: 'https://files.test/w/full/2000,/0/default.jpg', width: 1500)
  end

  it 'reads NASA, which is always named, and GBIF by the licence of the photo itself' do
    files
    links = [{ href: 'https://files.test/large', width: 1920, height: 1280 }, { href: 'https://files.test/orig', width: 8256, height: 5504 }]
    answers(/images-api\.nasa\.gov/, { collection: { items: [{ data: [{ nasa_id: 'iss071', title: 'Clouds', keywords: ['Earth'], location: 'Kennedy Space Center' }], links: links }] } })
    space = photo(:nasa, 'planet Earth')
    expect([space.width, space.page, space.credit, space.quiet?, space.place]).to eq([1920, 'https://images.nasa.gov/details/iss071', 'NASA', false, 'Kennedy Space Center'])

    media = ->(licence) { { identifier: 'http://files.test/bird', creator: 'Uku', license: licence }.compact }
    answers(/api\.gbif\.org/, { results: [{ key: 7, species: 'Parus major', country: 'Norway', stateProvince: 'Troms', media: [media.call('http://creativecommons.org/licenses/by-nc/4.0/'), media.call(nil), media.call('http://creativecommons.org/publicdomain/zero/1.0/')] }] })
    expect(photo(:gbif, 'bird Parus major').place).to eq('Troms, Norway')
    expect(told(photo(:gbif, 'bird Parus major'))).to eq(bank: 'gbif', width: 1500, height: 1000, author: 'Uku', licence: 'cc0', page: 'https://www.gbif.org/occurrence/7')
  end

  it 'reads the silhouettes of PhyloPic' do
    links = { license: { href: 'https://creativecommons.org/publicdomain/zero/1.0/' }, self: { title: 'Canis lupus' }, rasterFiles: [{ href: 'https://files.test/w.png', sizes: '1536x833' }] }
    answers('https://api.phylopic.org/images?filter_name=wolf', { build: 564 })
    answers(%r{api\.phylopic\.org/images\?.*build=564}, { _embedded: { items: [{ uuid: 'f7', attribution: 'Jeff Haight', _links: links }] } })

    expect(told(photo(:phylopic, 'silhouette of a wolf'))).to eq(bank: 'phylopic', width: 1536, height: 833, author: 'Jeff Haight', licence: 'cc0', page: 'https://www.phylopic.org/images/f7')
  end

  it 'keeps an answer, so that a bank is not asked twice for the same' do
    answers(pixabay, hits(eve: 'flowers'))
    2.times { photo(:pixabay) }

    expect(WebMock).to have_requested(:get, pixabay).once
  end
end
