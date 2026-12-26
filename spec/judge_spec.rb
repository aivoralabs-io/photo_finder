# frozen_string_literal: true

require 'photo_finder/sight'

RSpec.describe PhotoFinder::Judge do
  # A picture, told by how near each words are to it.
  def judge(near, see, old: false, **task)
    eyes = Object.new
    eyes.define_singleton_method(:words) { |text| [near.fetch(text, 0.0)] }
    verdict = described_class.new(eyes, PhotoFinder::Task.new(see: see, **task), old: old).call([1.0])
    [verdict.kind, verdict.why]
  end

  it 'is sure of the thing, and of nothing that is far from the words' do
    expect(judge({ 'cup' => 0.12 }, 'cup')).to eq([:shows, nil])
    expect(judge({ 'cup' => 0.05 }, 'cup')).to eq([:doubtful, 'the picture is not near enough to the words'])
    expect { judge({ 'cup' => 0.01 }, 'cup') }.to raise_error(PhotoFinder::Error, /something else/)
  end

  it 'asks for what makes the thing this one: the words with the opposite must be farther' do
    boots = { 'yellow rubber boots' => 0.1, 'yellow leather boots' => 0.12 }

    expect(judge(boots, 'yellow rubber boots')).to eq([:doubtful, 'not seen: rubber'])
    expect(judge(boots.merge('yellow leather boots' => 0.05), 'yellow rubber boots')).to eq([:shows, nil])
    expect(judge({ 'cup on a tall table' => 0.1, 'cup on a short table' => 0.2 }, 'cup on a tall table')).to eq([:shows, nil])
  end

  it 'asks for what a thing has with it too: a shoe with a velcro strap is not one with laces' do
    velcro = 'shoe with a velcro strap close up'
    flat = 'womens flat leather shoes with a hook and loop strap on a shelf'
    laced = { velcro => 0.1, velcro.sub('velcro', 'lace-up') => 0.12, flat => 0.15, flat.sub('hook and loop', 'lace-up') => 0.15,
              'shoe with a hook-and-loop strap' => 0.1, 'shoe with a lace-up strap' => 0.1 }

    expect(judge(laced, velcro)).to eq([:doubtful, 'not seen: velcro'])
    expect(judge(laced.merge(velcro => 0.13), velcro)).to eq([:shows, nil])
    expect(judge(laced, flat)).to eq([:doubtful, 'not seen: hook and loop'])
    womens = laced.transform_keys { _1.sub('womens', "women's") }
    expect(judge(womens, flat.sub('womens', "women's"))).to eq([:doubtful, 'not seen: hook and loop'])
    expect(judge(laced, 'shoe with a hook-and-loop strap')).to eq([:doubtful, 'not seen: hook and loop'])
    expect(judge({ 'cup with a lid on a tall table' => 0.1, 'cup with a lid on a short table' => 0.2 }, 'cup with a lid on a tall table')).to eq([:shows, nil])
  end

  it 'does not ask it of what a person holds, nor of what stands in a room' do
    { 'mechanic with a metal wrench' => %w[metal wooden], 'rustic dining room with wooden tables' => %w[wooden metal],
      'old street with a red tram' => %w[red blue], 'old house with a wooden gate' => %w[wooden metal] }.each do |see, (word, other)|
      expect(judge({ see => 0.12, see.sub(word, other) => 0.2 }, see)).to eq([:shows, nil]), see
    end
    portrait = { 'woman portrait with a red scarf' => 0.12, 'woman portrait with a blue scarf' => 0.2, 'a woman' => 0.1 }
    expect(judge(portrait, 'woman portrait with a red scarf')).to eq([:shows, nil])
  end

  it 'takes the opposites the task tells instead of the usual ones' do
    near = { 'shoes with straps' => 0.1, 'shoes with laces' => 0.11, 'black shoes' => 0.1, 'brown shoes' => 0.11 }

    expect(judge(near, 'shoes with straps')).to eq([:shows, nil])
    expect(judge(near, 'shoes with straps', opposites: { 'straps' => 'laces' })).to eq([:doubtful, 'not seen: straps'])
    expect(judge(near, 'black shoes', opposites: { 'black' => [] })).to eq([:shows, nil])
    expect(judge(near, 'black shoes')).to eq([:doubtful, 'not seen: black'])
    expect { PhotoFinder::Task.new(see: 'shoes', opposites: 'laces') }.to raise_error(PhotoFinder::TaskError, /opposites/)
  end

  it 'tells a neighbour from the thing' do
    near = { 'suede pumps' => 0.06, 'red heels' => 0.12, 'brown heels' => 0.02 }

    expect(judge(near, 'suede pumps', neighbours: ['red heels'])).to eq([:neighbour, 'a neighbour: red heels'])
  end

  it 'sees a woman instead of a man, the old instead of the young, and a person without the place' do
    person = { 'man portrait in a workshop' => 0.1, 'a man' => 0.08, 'a woman' => 0.02, 'man portrait' => 0.05 }

    expect(judge(person, 'man portrait in a workshop')).to eq([:shows, nil])
    expect(judge(person.merge('man portrait' => 0.099), 'man portrait in a workshop')).to eq([:doubtful, 'not seen: in a workshop'])
    expect { judge(person.merge('a woman' => 0.09), 'man portrait in a workshop') }.to raise_error(PhotoFinder::Error)
    expect(judge({ 'young man' => 0.1, 'old man' => 0.12, 'a man' => 0.1 }, 'young man')).to eq([:doubtful, 'not seen: young'])
  end

  it 'refuses a drawing, what must not be there, and the streets of a part of the world that is not wanted' do
    drawn = { 'yard' => 0.1, 'a drawing' => 0.12 }

    expect { judge(drawn, 'yard') }.to raise_error(PhotoFinder::Error)
    expect(judge(drawn, 'yard', old: true)).to eq([:shows, nil])
    expect { judge({ 'yard' => 0.1, 'car' => 0.09 }, 'yard', not: ['car']) }.to raise_error(PhotoFinder::Error)
    asia = { 'yard' => 0.1, 'an asian street' => 0.07, 'a european street' => 0.02 }
    expect { judge(asia, 'yard', not: ['asia']) }.to raise_error(PhotoFinder::Error)
    expect(judge(asia, 'yard')).to eq([:shows, nil])
  end
end
