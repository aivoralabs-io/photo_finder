# frozen_string_literal: true

RSpec.describe PhotoFinder::Words do
  it 'takes a photo only of the very thing' do
    shows = ->(about, words) { described_class.shows?(about, words) }

    expect(shows.call('coffee, cup, drink', 'cup of coffee on a wooden table')).to be(true)
    expect(shows.call('Cups with coffee', 'white cup of coffee')).to be(true)
    expect(shows.call('coffee, jug, table', 'cup of coffee')).to be(false)
    expect(shows.call('cup, tea', 'cup of coffee')).to be(false)
    expect(shows.call('salon, hair', 'beauty salon interior')).to be(false)
  end

  it 'is surer of a thing named first and with all that is said of it' do
    expect(described_class.score('coffee, cup', 'cup of coffee')).to eq(1.0)
    expect(described_class.score('a, b, c, d, e, f, coffee, cup', 'cup of coffee')).to eq(0.9)
    expect(described_class.score('white cup', 'white cup of coffee')).to eq(0.8)
    expect(described_class.score('jug', 'cup')).to eq(0)
  end

  it 'reads one and many alike' do
    one = { 'berries' => 'berry', 'glass' => 'glass', 'dishes' => 'dish', 'boxes' => 'box', 'houses' => 'house', 'tomatoes' => 'tomato', 'knives' => 'knife',
            'shoes' => 'shoe', 'cactus' => 'cactus', 'women' => 'woman', 'lens' => 'lens', 'roses' => 'rose', 'tennis' => 'tennis' }

    expect(one.keys.to_h { [_1, described_class.singular(_1)] }).to eq(one)
  end
end
