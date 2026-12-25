# frozen_string_literal: true

RSpec.describe PhotoFinder::Store do
  { 'in the memory' => ->(_) { PhotoFinder::Store::Memory.new }, 'in files' => ->(place) { PhotoFinder::Store::Files.new(place) } }.each do |name, made|
    it "keeps, counts and forgets #{name}" do
      store = made.call(folder)
      store.write('a', { 'till' => 5 }, expires_in: 60)
      store.write('old', 1, expires_in: -1)
      Array.new(8) { Thread.new { 5.times { store.increment('n', 1, expires_in: 60) } } }.each(&:join)

      expect([store.read('a'), store.read('old'), store.read('none'), store.increment('n')]).to eq([{ 'till' => 5 }, nil, nil, 41])
      store.delete('a')
      expect(store.read('a')).to be_nil
    end
  end

  it 'is told of once when it cannot be written, and the limits are kept in the memory' do
    File.write(File.join(folder, 'answers'), 'not a folder')
    said = StringIO.new
    PhotoFinder.configure do |config|
      config.folder = folder
      config.logger = Logger.new(said)
    end
    limits = [[4, 60]]

    expect(Array.new(4) { PhotoFinder::Rests.full(:one, limits) }.map(&:nil?)).to eq([true, true, true, false])
    PhotoFinder::Rests.keep('cup', [1], 60)
    expect(PhotoFinder::Rests.kept('cup')).to eq([1])
    expect(said.string.scan('the store:').size).to eq(1)
  end

  it 'cleans only the files of its own' do
    store = PhotoFinder::Store::Files.new(folder)
    store.write('a', 1)
    File.write(File.join(store.folder, 'notes.txt'), 'mine')

    expect(store.clean!(older_than: 60)).to eq(0)
    expect(store.clean!).to eq(1)
    expect(Dir.children(store.folder)).to eq(['notes.txt'])
  end
end
