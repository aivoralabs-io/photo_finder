# frozen_string_literal: true

RSpec.describe PhotoFinder::Look do
  it 'tells a picture without colour' do
    expect([scene(1), scene(1, grey: true)].map { described_class.new(_1).grey? }).to eq([false, true])
  end

  it 'takes a tinted one in a black frame for one without colour, but not a light in the dark' do
    tint = ->(x, y) { [120, 128 - (x % 3 * 3), 128 + (y % 3 * 3)] }
    framed = painted { |x, y| x < 2 || y < 2 || x > 37 || y > 23 ? [10, 128, 128] : tint.call(x, y) }
    lamp = painted { |x, y| x.between?(15, 25) && y.between?(8, 16) ? [240, 70, 180] : [10, 128, 128] }

    expect([framed, painted(&tint), lamp].map { described_class.new(_1).grey? }).to eq([true, false, false])
  end

  it 'gives a print, by which two alike are known' do
    one, other = [1, 2].map { described_class.new(scene(_1)).print }
    lighter = Random.new(5)
    again = described_class.new(painted do |x, y|
      any = Random.new(1)
      light = Array.new(5) { Array.new(5) { any.rand(20..235) } }
      [(light[y / 6][x / 8] + lighter.rand(-4..4)).clamp(0, 255), 128, 128]
    end).print

    expect(described_class).to be_alike(one, again)
    expect(described_class).not_to be_alike(one, other)
    expect(described_class).not_to be_alike(one, nil)
  end

  it 'has no print of a picture that is all alike, and says nothing of what it cannot read' do
    expect(described_class.new(painted { [90, 100, 150] }).print).to be_nil
    ['', 'text', jpeg, scene(1)[0, 200]].each do |bytes|
      expect(described_class.new(bytes)).to have_attributes(print: nil, grey?: false)
    end
  end
end
