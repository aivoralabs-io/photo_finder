# frozen_string_literal: true

RSpec.describe PhotoFinder::Picture do
  def read(bytes) = described_class.read(bytes)&.then { [_1.extension, _1.width, _1.height, _1.whole?] }

  it 'reads a JPEG, one that lies on its side too' do
    expect(read(jpeg(1500, 1000))).to eq(['jpg', 1500, 1000, true])
    expect(read(jpeg(1500, 1000, turned: true))).to eq(['jpg', 1000, 1500, true])
    expect(read(jpeg[0..-20])).to eq(['jpg', 1500, 1000, false])
  end

  it 'reads a PNG and sees a spoilt one' do
    png = PhotoFinder::Gradient.draw('cup', width: 30, height: 20)

    expect(read(png)).to eq(['png', 30, 20, true])
    expect(read(png[0..-5])).to eq(['png', 30, 20, false])
    expect(read(png.dup.tap { _1.setbyte(50, _1.getbyte(50) ^ 1) })).to eq(['png', 30, 20, false])
  end

  it 'reads GIF, WebP and AVIF' do
    webp = ->(name, data) { "RIFF#{[data.bytesize + 12].pack('V')}WEBP#{name}#{[data.bytesize].pack('V')}".b + data }

    expect(read("GIF89a\x05\0\x04\0;".b)).to eq(['gif', 5, 4, true])
    expect(read(webp.call('VP8X', [0, 99, 0, 0, 49, 0, 0].pack('VC6')))).to eq(['webp', 100, 50, true])
    expect(read(webp.call('VP8L', [0x2F, 99 | (49 << 14)].pack('CV')))).to eq(['webp', 100, 50, true])
    lossy = webp.call('VP8 ', [0, 0, 0, 0x9D, 1, 0x2A, 100, 50, 0].pack('C6vvC'))
    expect([read(lossy), read(lossy[0..-2])]).to eq([['webp', 100, 50, true], ['webp', 100, 50, false]])
    avif = "\0\0\0\x10ftypavif\0\0\0\0".b + "\0\0\0\x14ispe\0\0\0\0".b + [100, 50].pack('NN')
    expect(read(avif)).to eq(['avif', 100, 50, true])
    expect(read(avif + "\0\0\1\0mdat".b)).to eq(['avif', 100, 50, false])
  end

  it 'takes nothing else for a picture' do
    others = ['', '<html>', "\xFF\xD8\xFF".b, '<svg xmlns="http://www.w3.org/2000/svg"/>', "RIFF\0\0\0\0WEBP", 'x' * 100]

    expect(others.map { read(_1) }).to all(be_nil)
  end
end
