# frozen_string_literal: true

RSpec.describe PhotoFinder::Words do
  it 'takes a photo only of the very thing' do
    shows = ->(about, words) { described_class.shows?(about, words) }

    expect(shows.call('coffee, cup, drink', 'cup of coffee on a wooden table')).to be(true)
    expect(shows.call('coffee, jug, table', 'cup of coffee')).to be(false)
    expect(shows.call('cup, tea', 'cup of coffee')).to be(false)
    expect(shows.call('salon, hair', 'beauty salon interior')).to be(false)
  end

  it 'is surer of a thing named first, with all that is said of it, and much told' do
    score = ->(about, words) { described_class.score(about, words) }

    expect(score.call('coffee, cup, drink, spoon, table, morning, milk, saucer', 'cup of coffee')).to eq(1.0)
    expect(score.call('coffee, cup', 'cup of coffee')).to eq(0.95)
    expect(score.call('a, b, c, d, e, f, coffee, cup', 'cup of coffee')).to eq(0.94)
    expect(score.call('coffee, cup', 'old wooden cup of coffee')).to eq(0.7)
    expect(score.call('jug', 'cup')).to eq(0)
  end

  it 'keeps what makes the thing what it is' do
    { 'shoe cream' => 'ice, cream, cone', 'wooden shoe tree' => 'tree, park, wooden', 'theatre seat' => 'seat, car',
      'plumber fixing a sink' => 'sink, kitchen' }.each do |words, about|
      expect(described_class.score(about, words)).to eq(0)
    end
    expect(described_class.shows?('elderly, plumber, sink, pipe', 'plumber fixing a sink')).to be(true)
    expect(described_class.shows?('theater, seats, red', 'theatre seat')).to be(true)
    expect(described_class.shows?('barber, boy, haircut', 'child haircut')).to be(true)
  end

  it 'keeps the colour, which is the first one said' do
    expect(described_class.score('shoe, blue, leather, black', 'black shoes')).to eq(0)
    expect(described_class.score('shoe, leather', 'black shoes')).to eq(0)
    expect(described_class.shows?('shoe, leather, black, blue', 'black shoes')).to be(true)
    expect(described_class.shows?('cat, grey', 'gray cat')).to be(true)
    expect(described_class.shows?('boot, maroon', 'burgundy boots')).to be(true)
    expect(described_class.score('boot, red', 'rain boots', colours: ['yellow'])).to eq(0)
    expect(described_class.score('boot, red', 'boots', colours: ['yellow'])).to eq(0)
    expect(described_class.shows?('boot, wet', 'boots', colours: ['yellow'])).to be(true)
  end

  it 'takes what is not for a site only when asked, and doubts what is seldom meant' do
    expect(described_class.score('shoe, foot, blood, horror', 'shoe')).to eq(0)
    expect(described_class.shows?('blood, test, tube', 'blood test')).to be(true)
    expect(described_class.shows?('boot, baby, toy', 'boots')).to be(false)
    expect(described_class.shows?('boot, baby', 'baby boots')).to be(true)
    expect(described_class.shows?('woman, portrait, painting', 'woman portrait')).to be(false)
    expect(described_class.shows?('woman, portrait, painting', 'painting of a woman')).to be(true)
    expect(described_class.shows?('kitchen, flour, butter', 'kitchen')).to be(false)
    expect(described_class.shows?('kitchen, interior', 'kitchen')).to be(true)
  end

  it 'wants a word of the trade when told' do
    expect(described_class.score('letter, envelope, paper', 'letter', context: %w[alphabet typography])).to eq(0)
    expect(described_class.shows?('letter, alphabet', 'letter', context: %w[alphabet typography])).to be(true)
  end

  it 'reads one and many alike' do
    one = { 'berries' => 'berry', 'glass' => 'glass', 'dishes' => 'dish', 'boxes' => 'box', 'houses' => 'house', 'tomatoes' => 'tomato', 'knives' => 'knife',
            'shoes' => 'shoe', 'cactus' => 'cactus', 'women' => 'woman', 'lens' => 'lens', 'roses' => 'rose', 'tennis' => 'tennis' }

    expect(one.keys.to_h { [_1, described_class.singular(_1)] }).to eq(one)
  end
end
