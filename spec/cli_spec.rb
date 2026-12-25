# frozen_string_literal: true

RSpec.describe PhotoFinder::CLI do
  let(:out) { StringIO.new }
  let(:err) { StringIO.new }
  let(:tasks) { File.join(folder, 'tasks') }
  let(:photos) { File.join(folder, 'photos') }

  before do
    PhotoFinder.config.folder = File.join(folder, 'cache')
    answers(pixabay, hits(one: 'coffee, cup, black', two: 'coffee, cup, black'))
    %w[one two].each { file(_1) }
    keys(PIXABAY_API_KEY: 'pixa-secret')
  end

  def run(*args) = described_class.new(out: out, err: err).run(args)

  def task(name, text)
    path = File.join(tasks, "#{name}.yml")
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, text)
  end

  def about(name) = YAML.safe_load_file(File.join(photos, "#{name}.yml"))

  it 'finds by the words, with the keys of a file' do
    keys
    env = File.join(folder, 'keys.env')
    File.write(env, "OTHER=1\nexport PIXABAY_API_KEY=\"pixa-secret\" \n")

    expect(run('find', '--see', 'cup of coffee', '--out', photos, '--env', "#{env}.other")).to eq(1)
    expect(run('find', '--see', 'cup of coffee', '--out', photos, '--env', env)).to eq(0)
    expect(File.binread(File.join(photos, 'cup-of-coffee.jpg'))).to eq(jpeg(1280, 853))
    expect(about('cup-of-coffee')).to include('file' => 'cup-of-coffee.jpg', 'bank' => 'pixabay', 'licence' => 'pixabay')
    expect(out.string + err.string).not_to include('secret')
  end

  it 'finds for every task of a folder, a photo for each, and looks again only for what is worth it' do
    PhotoFinder.config.banks = [:pixabay]
    task('cup', 'see: cup of coffee')
    task('hall/cup', 'see: cup of black coffee')
    task('dragon', 'see: dragon')
    task('wrong', 'look: cup')

    expect(run('find', tasks, '--out', photos)).to eq(1)
    expect(out.string).to match(/photos: 2, gradients: 1, failed: 1, seconds: \d+\nrequests: 3 \(pixabay 3\)/)
    expect(err.string).to include('wrong: unknown in the task: look')
    expect([about('cup')['page'], about('hall/cup')['page']].uniq.size).to eq(2)
    expect(about('dragon')).to include('file' => 'dragon.png', 'placeholder' => true)

    File.delete(File.join(tasks, 'wrong.yml'))
    answers(pixabay, hits(dragon: 'dragon'))
    file('dragon')
    PhotoFinder.config.store = PhotoFinder::Store::Memory.new
    expect(run('find', tasks, '--out', photos)).to eq(0)
    expect(about('dragon')).to include('placeholder' => true)
    expect(run('find', tasks, '--out', photos, '--again')).to eq(0)
    expect(about('dragon')).to include('file' => 'dragon.jpg')
    expect(File.exist?(File.join(photos, 'dragon.png'))).to be(false)
  end

  it 'waits for the limits of the banks, no longer than told' do
    PhotoFinder.config.banks = [:pixabay]
    PhotoFinder.config.within = 0.5
    PhotoFinder.config.limits = { pixabay: [[1, 2]] }
    task('cup', 'see: cup of coffee')
    task('mug', 'see: coffee cup')

    expect(run('find', tasks, '--out', photos, '--wait', '30')).to eq(0)
    expect(out.string).to include('photos: 2, gradients: 0, failed: 0')
    expect(err.string).to match(/(cup|mug): waits for the limits of the banks, [1-4] s/)
    PhotoFinder.config.store = PhotoFinder::Store::Memory.new
    PhotoFinder.config.limits = { pixabay: [[1, 86_400]] }
    task('table', 'see: cup of black coffee')
    task('spoon', 'see: black cup of coffee')
    expect(run('find', tasks, '--out', photos, '--wait', '1')).to eq(0)
    expect(out.string).to include('photos: 0, gradients: 2, failed: 0').or include('photos: 1, gradients: 1, failed: 0')
  end

  it 'finds another instead of a photo' do
    PhotoFinder.config.banks = [:pixabay]
    run('find', '--see', 'cup of coffee', '--out', photos)
    path = File.join(photos, 'cup-of-coffee.jpg')

    expect(run('another', path)).to eq(0)
    expect(about('cup-of-coffee')['page']).to eq('https://pixabay.com/photos/two/')
    expect(run('another', path)).to eq(1)
    expect(err.string).to include('stays, there is no other')
    expect(run('another')).to eq(2)
  end

  it 'does not write over a task' do
    task('cup', 'see: cup of coffee')

    expect(run('find', tasks, '--out', tasks)).to eq(2)
    expect(run('find', File.join(tasks, 'cup.yml'), '--out', tasks)).to eq(1)
    expect(File.read(File.join(tasks, 'cup.yml'))).to eq('see: cup of coffee')
  end

  it 'tells of the banks, and leaves out those not wanted' do
    expect(run('banks')).to eq(0)
    expect(out.string).to match(/^pixabay +on +needs PIXABAY_API_KEY$/).and match(/^openverse +no key +needs OPENVERSE_CLIENT_ID and OPENVERSE_CLIENT_SECRET$/).and match(/^met +on +needs no key$/)
    expect(run('find', '--see', 'cup of coffee', '--out', photos, '--without', 'pixabay')).to eq(0)
    expect(about('cup-of-coffee')).to include('placeholder' => true)
    expect(run('find', '--see', 'cup', '--without', 'pixabai')).to eq(2)
  end

  it 'tells how it is used' do
    expect([run('help'), run('find', '--help'), run('--version')]).to eq([0, 0, 0])
    expect([run('fly'), run('find'), run('find', 'none.yml'), run('find', '--shape', 'round')]).to eq([2, 2, 2, 2])
  end
end
