# frozen_string_literal: true

RSpec.describe PhotoFinder::Used do
  def photo(name, about, author: name, **) = PhotoFinder::Photo.new(page: "https://files.test/#{name}", about: about, author: author, **)

  let(:about) { 'cat, sofa, sleep, home, pet, whisker' }

  it 'takes a photo once' do
    used = described_class.new(['https://files.test/old'])

    expect(%w[old new new].map { used.take!(photo(_1, about)) }).to eq([false, true, false])
    used.free!('https://files.test/new')
    expect(used.take!(photo('new', about))).to be(true)
  end

  it 'refuses the next one of a series, but not another photo of the author' do
    used = described_class.new
    used.take!(photo('one', about, author: 'Ann'))

    expect(used.take!(photo('two', 'cat, sofa, sleep, home, pet, window', author: 'Ann'))).to be(false)
    expect(used.take!(photo('three', 'cat, sofa, sleep, home, pet, window', author: 'Bob'))).to be(true)
    expect(used.take!(photo('four', 'cat, tree, bird, garden, summer, leaf', author: 'Ann'))).to be(true)
    expect(used.take!(photo('five', about, author: 'Cid'))).to be(false)
  end

  it 'refuses one that looks alike, whatever is told of it' do
    print = PhotoFinder::Look.new(scene(1)).print
    used = described_class.new([{ 'page' => 'https://files.test/old', 'look' => print.to_s(16) }])

    expect(used.take!(photo('copy', about), look: print)).to be(false)
    expect(used.take!(photo('other', about), look: PhotoFinder::Look.new(scene(2)).print)).to be(true)
  end

  it 'keeps a list in a file, from run to run' do
    log = described_class::Log.new(File.join(folder, 'lists', 'used.jsonl'))
    expect(log.to_a).to eq([])
    described_class.new(log).keep!({ 'page' => 'https://files.test/one', 'about' => about })

    expect(described_class.new(log).take!(photo('one', about))).to be(false)
  end
end
