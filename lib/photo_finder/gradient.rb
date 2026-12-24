# frozen_string_literal: true

require 'zlib'

module PhotoFinder
  # The last of the choices: a calm gradient of the shape and the size asked, made without a network, a key or a library. Of the
  # colours given, else of the ident: the same each time, a little other for the one beside.
  module Gradient
    LARGEST = 4000
    # how far the light and the dark ends stand from the middle
    ENDS = [0.35, -0.12].freeze

    module_function

    # The bytes of a PNG.
    def draw(ident, width:, height:, colours: [])
      width, height = [width, height].map { _1.clamp(1, LARGEST) }
      seed = Digest::SHA256.hexdigest(ident.to_s)[0, 12].to_i(16)
      first, last = ends(seed, colours)
      first, last = last, first if (seed / 4).odd?
      # the colours lie on one long line, each row is a piece of it; lean: how much further the bottom row begins
      lean = (width * [0.5, 1, 1.5, 2][seed % 4]).round
      line = line(width + lean, first, last)
      rows = Array.new(height) { |y| "\0".b + line.byteslice(y * lean / height * 3, width * 3) }.join
      png(width, height, rows)
    end

    def line(size, first, last)
      Array.new(size) do |x|
        part = x / size.to_f
        first.zip(last).map { |from, to| (from + ((to - from) * part)).round.clamp(0, 255) }
      end.flatten.pack('C*')
    end

    def png(width, height, rows)
      head = [width, height, 8, 2, 0, 0, 0].pack('NNC5')
      Picture::PNG + chunk('IHDR', head) + chunk('IDAT', Zlib.deflate(rows, 6)) + chunk('IEND', ''.b)
    end

    def chunk(name, data) = [data.bytesize].pack('N') + name.b + data + [Zlib.crc32(name.b + data)].pack('N')

    def ends(seed, colours)
      given = colours.map(&:to_s).grep(/\A#\h{6}\z/).map { |one| one.delete('#').scan(/../).map(&:hex) }
      base = given[seed % given.size] if given.any?
      base ||= calm((seed / 8) % 360)
      ENDS.map { |share| base.map { |one| share.positive? ? one + ((255 - one) * share) : one * (1 + share) } }
    end

    # A soft colour of the hue: little of it, neither light nor dark.
    def calm(hue)
      light = 0.66
      part = 0.22 * [light, 1 - light].min
      [0, 8, 4].map { |n| (n + (hue / 30.0)) % 12 }.map { |k| (light - (part * [k - 3, 9 - k, 1].min.clamp(-1, 1))) * 255 }
    end
  end
end
