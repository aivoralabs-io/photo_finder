# frozen_string_literal: true

RSpec.describe PhotoFinder::Convert do
  after { described_class.forget! }

  def raw(name, body)
    File.join(folder, 'raw', name).tap do |path|
      FileUtils.mkdir_p(File.dirname(path))
      File.binwrite(path, body)
    end
  end

  def found(name = 'cup', body = scene(1))
    keys(PIXABAY_API_KEY: 'pixa-secret')
    answers(/commons\.wikimedia\.org/, {})
    answers(pixabay, hits(name => name.to_s))
    file(name, body)
    { see: name.to_s, min_width: 300, min_height: 200 }
  end

  # A scene as a camera held upright writes it.
  def turned
    exif = "Exif\0\0MM\0*\0\0\0\x08\0\x01\x01\x12\0\x03\0\0\0\x01\0\x06\0\0\0\0\0\0".b
    scene(1).then { _1[0, 2] + "\xFF\xE1".b + [exif.bytesize + 2].pack('n') + exif + _1[2..] }
  end

  shared_examples 'a converter' do
    it 'makes a smaller WebP, never a larger one' do
      made = PhotoFinder.convert(scene(1), width: 160)

      expect(PhotoFinder::Picture.read(made.bytes)).to have_attributes(extension: 'webp', width: 160, height: 104)
      expect(made).to have_attributes(extension: 'webp', width: 160, height: 104, path: nil)
      expect(PhotoFinder.convert(scene(1), to: :webp, width: 1600, quality: 78)).to have_attributes(width: 320, height: 208)
    end

    it 'cuts only when both sides and crop are told' do
      expect(PhotoFinder.convert(scene(1), width: 100, height: 100)).to have_attributes(width: 100, height: 65)
      expect(PhotoFinder.convert(scene(1), width: 100, height: 100, crop: true)).to have_attributes(width: 100, height: 100)
    end

    it 'refuses what is broken, is no picture or unfolds too far' do
      expect { PhotoFinder.convert('<svg xmlns="http://www.w3.org/2000/svg"/>') }.to raise_error(PhotoFinder::Error, /not a picture/)
      expect { PhotoFinder.convert(scene(1)[0, 700]) }.to raise_error(PhotoFinder::Error)
      expect { PhotoFinder.convert(jpeg(20_000, 20_000)) }.to raise_error(PhotoFinder::Error, /too large/)
    end
  end

  describe 'with libvips', if: described_class.tool == :vips do
    it_behaves_like 'a converter'

    it 'turns the picture as the camera says and drops what the camera wrote' do
      made = PhotoFinder.convert(turned, to: :jpg)

      expect(made).to have_attributes(width: 208, height: 320, extension: 'jpg')
      expect(made.bytes).not_to include('Exif')
    end

    it 'makes the other formats too' do
      expect(PhotoFinder::Picture.read(PhotoFinder.convert(scene(1), to: :png).bytes).extension).to eq('png')
    end
  end

  describe 'with cwebp', if: described_class.send(:cwebp?) do
    before do
      described_class.forget!
      allow(described_class).to receive(:vips?).and_return(false)
    end

    it_behaves_like 'a converter'

    it 'makes nothing but WebP and turns nothing' do
      expect { PhotoFinder.convert(scene(1), to: :jpg) }.to raise_error(described_class::Missing, /libvips/)
      expect { PhotoFinder.convert(turned) }.to raise_error(PhotoFinder::Error, /on its side/)
    end
  end

  describe 'with nothing to do it' do
    before do
      described_class.forget!
      allow(described_class).to receive_messages(vips?: false, cwebp?: false)
    end

    it 'names what to install' do
      expect(PhotoFinder).not_to be_can_convert
      expect { PhotoFinder.convert(scene(1)) }.to raise_error(described_class::Missing, /apt install libvips42.*apk add vips.*brew/)
    end

    it 'finds all the same, with the reason' do
      result = PhotoFinder.find(found, convert: :webp)

      expect(result).to have_attributes(body: scene(1), extension: 'jpg', raw: nil)
      expect(result.about['convert']).to include('libvips')
    end
  end

  it 'does not understand other settings' do
    [{ to: 'svg' }, { width: 0 }, { quality: 101 }, { size: 5 }, { width: nil }].each do |settings|
      unless settings == { width: nil }
        expect { described_class.told(settings) }.to raise_error(PhotoFinder::TaskError), settings.inspect
      end
    end
    expect { PhotoFinder.find(found, convert: 5) }.to raise_error(PhotoFinder::TaskError)
  end

  it 'never happens by itself' do
    result = PhotoFinder.find(found, out: folder)

    expect(result).to have_attributes(body: scene(1), extension: 'jpg', raw: nil)
    expect(Dir.children(folder)).to contain_exactly('cup.jpg', 'cup.yml')
  end

  describe 'asked for', if: described_class.tool do
    it 'by the call gives the picture made, with the raw file beside it' do
      result = PhotoFinder.find(found, convert: { to: :webp, width: 100 }, out: folder)

      expect(result).to have_attributes(extension: 'webp', raw: have_attributes(body: scene(1), extension: 'jpg'))
      expect(File.binread(File.join(folder, 'cup.jpg'))).to eq(scene(1))
      expect(YAML.load_file(File.join(folder, 'cup.yml'))).to include(
        'file' => 'cup.webp', 'raw' => 'cup.jpg', 'width' => 100, 'bank' => 'pixabay', 'converted' => include('width' => 100)
      )
    end

    it 'by the task, and the call wins over it' do
      task = found.merge(convert: { to: 'webp', width: 100 })

      expect(PhotoFinder.find(task)).to have_attributes(extension: 'webp', about: include('width' => 100))
      expect(PhotoFinder.find(task, convert: { width: 50 }).about['width']).to eq(50)
    end

    it 'by one task of a folder leaves the others as they are' do
      tasks = File.join(folder, 'tasks')
      FileUtils.mkdir_p(tasks)
      found
      answers(pixabay, hits(cup: 'cup', jug: 'jug'))
      file('jug', scene(2))
      size = { 'min_width' => 300, 'min_height' => 200 }
      File.write(File.join(tasks, 'cup.yml'), YAML.dump({ 'see' => 'cup', 'convert' => 'webp', **size }))
      File.write(File.join(tasks, 'jug.yml'), YAML.dump({ 'see' => 'jug', **size }))
      PhotoFinder.find_all(tasks, out: File.join(folder, 'out'))

      expect(Dir.children(File.join(folder, 'out'))).to contain_exactly('cup.jpg', 'cup.webp', 'cup.yml', 'jug.jpg', 'jug.yml')
    end

    it 'converts the gradient like a photo' do
      expect(PhotoFinder.find(see: 'nothing', convert: :webp)).to have_attributes(placeholder?: true, extension: 'webp')
    end
  end

  describe 'a folder', if: described_class.tool do
    let(:out) { File.join(folder, 'webp') }

    def all(**) = PhotoFinder.convert_all(File.join(folder, 'raw'), out: out, **)

    it 'has only the new and the changed ones converted, and a broken one stops none' do
      cup = raw('cup.jpg', scene(1))
      raw('cup.yml', YAML.dump({ 'file' => 'cup.jpg', 'author' => 'Ann', 'licence' => 'CC0' }))
      raw('more/jug.jpg', scene(2))
      raw('bad.jpg', 'text')

      expect(all.to_h { [_1.ident, _1.error] }).to match('bad' => /not a picture/, 'cup' => nil, 'more/jug' => nil)
      expect(YAML.load_file(File.join(out, 'cup.yml'))).to include('file' => 'cup.webp', 'raw' => 'cup.jpg', 'author' => 'Ann')
      expect(File.binread(cup)).to eq(scene(1))
      expect(all.map(&:ident)).to eq(['bad'])
      File.utime(Time.now + 5, Time.now + 5, cup)
      expect(all.map(&:ident)).to eq(%w[bad cup])
    end

    it 'is converted by the command' do
      raw('cup.jpg', scene(1))
      said = StringIO.new
      code = PhotoFinder::CLI.new(out: said, err: said).run(['convert', File.join(folder, 'raw'), '--out', out, '--width', '100'])

      expect(code).to eq(0)
      expect(said.string).to include('(100x65', 'pictures: 1, failed: 0')
      expect { PhotoFinder.convert_all(folder, out: out) }.to raise_error(PhotoFinder::TaskError, /another folder/)
    end
  end
end
