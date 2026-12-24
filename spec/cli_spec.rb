# frozen_string_literal: true

RSpec.describe PhotoFinder::CLI do
  let(:out) { StringIO.new }
  let(:err) { StringIO.new }
  let(:tasks) { File.join(folder, 'tasks') }
  let(:photos) { File.join(folder, 'photos') }

  before do
    PhotoFinder.config.folder = File.join(folder, 'cache')
    answers(pixabay, hits(one: 'coffee, cup', two: 'coffee, cup'))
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

    expect(run('find', '--see', 'cup of coffee', '--out', photos, '--env', env)).to eq(0)
    expect(File.binread(File.join(photos, 'cup-of-coffee.jpg'))).to eq(jpeg(1280, 853))
    expect(about('cup-of-coffee')).to include('file' => 'cup-of-coffee.jpg', 'bank' => 'pixabay', 'licence' => 'pixabay')
    expect(out.string + err.string).not_to include('secret')
  end

  it 'finds for every task of a folder, a photo for each, and looks again only for what is worth it' do
    PhotoFinder.config.banks = [:pixabay]
    task('cup', 'see: cup of coffee')
    task('hall/cup', 'see: white cup of coffee')
    task('dragon', 'see: dragon')
    task('wrong', 'look: cup')

    expect(run('find', tasks, '--out', photos)).to eq(1)
    expect(out.string).to include('photos: 2, gradients: 1, failed: 1')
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

  it 'does not write over a task' do
    task('cup', 'see: cup of coffee')

    expect(run('find', tasks, '--out', tasks)).to eq(2)
    expect(run('find', File.join(tasks, 'cup.yml'), '--out', tasks)).to eq(1)
    expect(File.read(File.join(tasks, 'cup.yml'))).to eq('see: cup of coffee')
  end

  it 'tells how it is used' do
    expect([run('help'), run('find', '--help'), run('--version')]).to eq([0, 0, 0])
    expect([run('fly'), run('find'), run('find', 'none.yml'), run('find', '--shape', 'round')]).to eq([2, 2, 2, 2])
  end
end
