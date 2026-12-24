# frozen_string_literal: true

require 'photo_finder/dots'

RSpec.describe PhotoFinder::Dots do
  it 'reads the waves of each part' do
    light, blue, red = described_class.new(painted(3, 2) { |x, y| [100 + (x * 10), 128 + y, 120] }).parts

    expect(light).to include(height: 16, width: 24, quant: [8] * 64)
    expect(light[:waves].map { |row| row.map(&:first) }).to eq([[-28, -18, -8]] * 2)
    expect(blue[:waves].map { |row| row.map(&:first) }).to eq([[0, 0, 0], [1, 1, 1]])
    expect(red[:waves].flatten.sum).to eq(-48)
  end

  it 'reads nothing of what is not a JPEG' do
    expect(described_class.new('text').parts).to be_nil
  end
end
