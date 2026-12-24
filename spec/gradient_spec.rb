# frozen_string_literal: true

RSpec.describe PhotoFinder::Gradient do
  def dots(png)
    head = PhotoFinder::Picture::PNG.bytesize + 25
    size = png[head, 4].unpack1('N')
    Zlib.inflate(png[head + 8, size])
  end

  it 'is a whole picture of the size, the same for the same ident' do
    png = described_class.draw('cup', width: 300, height: 200)

    expect(PhotoFinder::Picture.read(png)).to have_attributes(extension: 'png', width: 300, height: 200, whole?: true)
    expect(dots(png).bytesize).to eq(200 * ((300 * 3) + 1))
    expect(described_class.draw('cup', width: 300, height: 200)).to eq(png)
    expect(described_class.draw('jug', width: 300, height: 200)).not_to eq(png)
  end

  it 'is of the colours given' do
    row = dots(described_class.draw('cup', width: 100, height: 1, colours: ['#ff0000', 'no colour']))[1..].bytes.each_slice(3).to_a

    expect(row).to all(satisfy { |red, green, blue| red > 200 && green == blue && green < 100 })
  end
end
