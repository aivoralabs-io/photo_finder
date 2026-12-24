# frozen_string_literal: true

module PhotoFinder
  # A picture by its bytes: what it is, its size as it is shown, and whether it is whole. Read by the form of the file, without a
  # library: the dots themselves are not looked at (Configuration#check is for that).
  class Picture
    PNG = "\x89PNG\r\n\x1A\n".b.freeze
    # the sides of a sane picture
    SIDES = (1..40_000)

    attr_reader :extension, :width, :height

    # nil — not a picture we know. The first part of a file will do.
    def self.read(bytes)
      bytes = bytes.b
      extension, width, height = known(bytes)
      new(extension, width, height, bytes) if SIDES.cover?(width) && SIDES.cover?(height)
    rescue NoMethodError, TypeError # the bytes ended before the size
      nil
    end

    def self.known(bytes)
      if bytes.start_with?("\xFF\xD8\xFF".b) then ['jpg', *Jpeg.new(bytes).size]
      elsif bytes.start_with?(PNG) && bytes[12, 4] == 'IHDR' then ['png', *bytes[16, 8].unpack('NN')]
      elsif bytes.match?(/\AGIF8[79]a/n) then ['gif', *bytes[6, 4].unpack('vv')]
      elsif bytes[0, 4] == 'RIFF' && bytes[8, 4] == 'WEBP' then ['webp', *webp(bytes)]
      elsif bytes[4, 4] == 'ftyp' && bytes[8, 24].match?(/avi[fs]/n) then ['avif', *avif(bytes)]
      end
    end

    def self.webp(bytes)
      case bytes[12, 4]
      when 'VP8X' then [0, 3].map { |at| 1 + (bytes[24 + at, 3] + "\0".b).unpack1('V') }
      when 'VP8L'
        bits = bytes[21, 4].unpack1('V')
        [(bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1]
      when 'VP8 ' then bytes[26, 4].unpack('vv').map { _1 & 0x3FFF }
      end
    end

    # The largest of the pictures in the file: it may keep a small copy.
    def self.avif(bytes) = bytes.scan(/ispe.{4}(.{8})/mn).map { _1.first.unpack('NN') }.max_by { |width, height| width * height }

    private_class_method :known, :webp, :avif

    def initialize(extension, width, height, bytes)
      @extension = extension
      @width = width
      @height = height
      @bytes = bytes
    end

    # The file was not cut.
    def whole?
      case extension
      when 'jpg' then Jpeg.new(@bytes).whole?
      when 'png' then png_whole?
      when 'gif' then @bytes.sub(/\0+\z/n, '').end_with?(';')
      when 'webp' then @bytes.bytesize >= @bytes[4, 4].unpack1('V') + 8
      else boxes_whole?
      end
    end

    # How it must be turned to be shown right, as the camera says; 1 — it lies as it should.
    def orientation = extension == 'jpg' ? Jpeg.new(@bytes).orientation : 1

    private

    # Every piece with its sum, to the last one.
    def png_whole?
      at = PNG.bytesize
      while (size = @bytes[at, 4]&.unpack1('N'))
        name_and_data = @bytes[at + 4, size + 4]
        return false unless name_and_data && @bytes[at + 8 + size, 4]&.unpack1('N') == Zlib.crc32(name_and_data)
        return true if name_and_data.start_with?('IEND')

        at += size + 12
      end
      false
    end

    def boxes_whole?
      at = 0
      while at < @bytes.bytesize
        size, name = @bytes[at, 8].unpack('Na4')
        return true if size.zero? && name == 'mdat' # to the end of the file
        return false if size < 8

        at += size
      end
      at == @bytes.bytesize
    end

    # The pieces of a JPEG before its picture.
    class Jpeg
      FRAMES = [*0xC0..0xCF] - [0xC4, 0xC8, 0xCC]
      SCAN = 0xDA
      ALONE = [0x01, *0xD0..0xD8].freeze

      def initialize(bytes) = @bytes = bytes

      # As it is shown: a photo of a camera may lie on its side.
      def size
        each_piece do |mark, at, _|
          next unless FRAMES.include?(mark)

          height, width = @bytes[at + 1, 4].unpack('nn')
          return orientation >= 5 ? [height, width] : [width, height]
        end
        nil
      end

      def orientation
        each_piece do |mark, at, length|
          return 1 if FRAMES.include?(mark) || mark == SCAN

          found = told(@bytes[at, length]) if mark == 0xE1
          return found if found
        end
        1
      end

      # The end stands after the beginning of the picture (the small copy inside has an end of its own).
      def whole?
        each_piece { |mark, at, _| return @bytes.byterindex("\xFF\xD9".b).to_i > at if mark == SCAN }
        false
      end

      private

      def each_piece
        at = 2
        while @bytes.getbyte(at) == 0xFF
          mark = @bytes.getbyte(at + 1)
          next at += 1 if mark == 0xFF
          next at += 2 if ALONE.include?(mark)

          length = @bytes[at + 2, 2]&.unpack1('n') or return
          yield mark, at + 4, length - 2
          at += 2 + length
        end
      end

      def told(data)
        return unless data&.start_with?('Exif')

        tiff = data[6..]
        short, long = tiff.start_with?('II') ? %w[v V] : %w[n N]
        first = tiff[4, 4].unpack1(long)
        tiff[first, 2].unpack1(short).times do |i|
          entry = tiff[first + 2 + (i * 12), 12]
          return entry[8, 2].unpack1(short).clamp(1, 8) if entry[0, 2].unpack1(short) == 0x0112
        end
        nil
      rescue NoMethodError, TypeError
        nil
      end
    end
  end
end
