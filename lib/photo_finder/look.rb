# frozen_string_literal: true

module PhotoFinder
  # How a JPEG looks, without a library: whether it has any colour, and a print to tell that two of them look alike. Only the
  # mean of each square of 8 dots is read, so a small copy takes some thousandths of a second.
  class Look
    # the spread of the colour, of 255, under which a picture has none; and that of a tinted one in a black frame
    NONE = 0.9
    FRAMED = 5
    DARK = 40
    # the share of the squares at the edge that are dark
    EDGE = 0.92
    # a larger one takes too long
    BLOCKS = 40_000
    BASELINE = [0xC0, 0xC1, 0xC2].freeze
    PROGRESSIVE = 0xC2

    Part = Struct.new(:id, :across, :down, :quant, :means, :columns)

    # the sides of the print
    PRINT = 9
    # two parts are told apart by so much light
    STEP = 3
    # of the signs that either of two has, so many may differ when they look alike
    ALIKE = 0.3
    FEWEST = 16

    # Whether two prints are of pictures that look alike.
    def self.alike?(one, other)
      return false unless one && other

      signs = (one | other).to_s(2).count('1')
      signs >= FEWEST && (one ^ other).to_s(2).count('1') <= signs * ALIKE
    end

    def initialize(bytes)
      @bytes = bytes.b
      @quants = {}
      @tables = {}
      @restart = 0
      read
    rescue NoMethodError, TypeError, IndexError, ZeroDivisionError
      @parts = nil # a broken one
    end

    # Whether it is black and white. A file that is not understood is not.
    def grey? = !spread.nil? && spread < (framed? ? FRAMED : NONE)

    # A number of 144 signs: whether each part of the picture is lighter than the next one, along and across. nil — not known,
    # or all of it is alike.
    def print
      rows = light or return
      small = Array.new(PRINT) { |row| Array.new(PRINT) { |column| part(rows, row, column) } }
      along = small.flat_map { |row| row.each_cons(2).map { |one, other| one > other + STEP } }
      across = small.transpose.flat_map { |row| row.each_cons(2).map { |one, other| one > other + STEP } }
      signs = along + across
      signs.inject(0) { |sum, sign| (sum << 1) | (sign ? 1 : 0) } if signs.uniq.size > 1
    end

    # 0 — no colour at all; nil — not known.
    def spread
      return unless @parts
      return 0 if @parts.size == 1
      return unless @parts.size == 3 && @parts.all? { _1.means.any? }

      Math.sqrt(@parts.last(2).sum { |part| variance(part.means) })
    end

    # Dark on all the sides, and not within.
    def framed?
      rows = light or return false
      return false if rows.size < 8 || rows.first.size < 8

      sides = [rows.first, rows.last, rows.map(&:first), rows.map(&:last)]
      sides.all? do |side|
        side.count do |mean|
          mean < DARK
        end >= side.size * EDGE
      end && rows.flatten.sum / rows.flatten.size > DARK * 1.5
    end

    private

    # The light of the squares, row by row, without those outside of the picture.
    def light
      part = @parts&.first or return
      return if part.means.empty? || part.means.include?(nil)

      part.means.each_slice(part.columns).map { _1.first((@width / 8.0).ceil) }.first((@height / 8.0).ceil)
    end

    def part(rows, row, column)
      some = share(rows, row).flat_map { share(_1, column) }
      some.sum / some.size
    end

    def share(list, at)
      from = at * list.size / PRINT
      list[from..[((at + 1) * list.size / PRINT) - 1, from].max]
    end

    def variance(means)
      middle = means.sum / means.size
      means.sum { (_1 - middle)**2 } / means.size
    end

    def read
      at = 2
      while @bytes.getbyte(at) == 0xFF
        mark = @bytes.getbyte(at + 1)
        next at += 1 if mark == 0xFF
        break if mark == 0xD9

        size = @bytes[at + 2, 2].unpack1('n')
        data = @bytes[at + 4, size - 2]
        at += 2 + size
        next piece(mark, data) unless mark == 0xDA

        at = scan(data, at)
        break if enough?
      end
    end

    def enough? = @parts.all? { _1.means.any? }

    def piece(mark, data)
      case mark
      when 0xDB then quants(data)
      when 0xC4 then tables(data)
      when 0xDD then @restart = data.unpack1('n')
      when *BASELINE then frame(mark, data)
      when 0xC3, 0xC5..0xC7, 0xC9..0xCF then raise TypeError, 'another way of packing'
      end
    end

    def quants(data)
      until data.empty?
        wide, id = data.getbyte(0).divmod(16)
        @quants[id] = wide.zero? ? data.getbyte(1) : data[1, 2].unpack1('n')
        data = data[(wide.zero? ? 65 : 129)..]
      end
    end

    # For each 16 bits: the length of the code they begin with, and its value.
    def tables(data)
      until data.empty?
        id = data.getbyte(0)
        counts = data[1, 16].bytes
        values = data[17, counts.sum].bytes
        table = []
        counts.each.with_index(1) do |count, length|
          values.shift(count).each { |value| table.fill((length << 8) | value, table.size, 1 << (16 - length)) }
        end
        @tables[id] = table
        data = data[(17 + counts.sum)..]
      end
    end

    def frame(mark, data)
      @progressive = mark == PROGRESSIVE
      @height, @width, count = data[1, 5].unpack('nnC')
      @parts = Array.new(count) do |i|
        id, sides, quant = data[6 + (i * 3), 3].bytes
        Part.new(id, sides >> 4, sides & 15, quant, [])
      end
      raise TypeError, 'not of light and colour' if @parts.map(&:id) == 'RGB'.bytes || (@width * @height / 64) > BLOCKS

      @across = (@width / (8.0 * @parts.map(&:across).max)).ceil
      @down = (@height / (8.0 * @parts.map(&:down).max)).ceil
    end

    # Reads the means of the parts of this scan and gives the place after it.
    def scan(data, from)
      count = data.getbyte(0)
      parts = Array.new(count) do |i|
        id, tables = data[1 + (i * 2), 2].bytes
        [@parts.find { _1.id == id }, @tables[tables >> 4], @tables[0x10 | (tables & 15)]]
      end
      first, last, exact = data[1 + (count * 2), 3].bytes
      high, low = exact.divmod(16)
      ends = from
      ends += 1 until (ends = @bytes.byteindex("\xFF".b, ends)) && ![0, *0xD0..0xD7].include?(@bytes.getbyte(ends + 1))
      return ends unless wanted?(first, high)

      pieces = @bytes[from...ends].split(/\xFF[\xD0-\xD7]/n).map { _1.gsub("\xFF\0".b, "\xFF".b) }
      parts.map(&:first).each { _1.columns = columns(_1, parts.one?) }
      units(parts).then { |total, step| decode(pieces, parts, total, step, [first, last, high, low]) }
      ends
    end

    # Not what follows the means, or makes them finer.
    def wanted?(first, high) = first.zero? && high.zero?

    # A part alone in a scan has no squares outside of the picture.
    def columns(part, alone)
      alone ? (@width * part.across / (8.0 * @parts.map(&:across).max)).ceil : @across * part.across
    end

    def units(parts)
      return [@across * @down, parts.map { |part, _| part.across * part.down }] if parts.size > 1

      part = parts.first.first
      [columns(part, true) * (@height * part.down / (8.0 * @parts.map(&:down).max)).ceil, [1]]
    end

    def decode(pieces, parts, total, step, bounds)
      shift = bounds.last
      parts.map(&:first).each_with_index { |part, i| part.means = Array.new(total * step[i]) }
      pieces.each_with_index do |piece, number|
        @bits = Bits.new(piece)
        before = Array.new(parts.size, 0)
        start = number * @restart
        (start...(@restart.zero? ? total : [start + @restart, total].min)).each do |unit|
          parts.each_with_index do |(part, means, rest), i|
            step[i].times do |block|
              before[i] += @bits.number(@bits.code(means) & 255)
              @bits.skip(rest) unless @progressive
              part.means[place(part, unit, block, step[i])] = 128 + ((before[i] << shift) * @quants[part.quant] / 8.0)
            end
          end
        end
      end
    end

    def place(part, unit, block, step)
      return unit if step == 1

      row, column = unit.divmod(@across)
      down, right = block.divmod(part.across)
      (((row * part.down) + down) * part.columns) + (column * part.across) + right
    end

    # The bits of a scan.
    class Bits
      def initialize(bytes)
        @bytes = bytes
        @at = 0
        @held = 0
        @count = 0
      end

      def code(table)
        fill if @count < 16
        found = table[(@held >> (@count - 16)) & 0xFFFF]
        @count -= found >> 8
        found
      end

      # A number of so many bits; the small half of them is below zero.
      def number(size)
        return 0 if size.zero?

        fill if @count < size
        @count -= size
        value = (@held >> @count) & ((1 << size) - 1)
        value < (1 << (size - 1)) ? value - (1 << size) + 1 : value
      end

      # What is finer than the mean of the square.
      def skip(table)
        at = 1
        while at < 64
          value = code(table) & 255
          size = value & 15
          return if size.zero? && value != 0xF0

          fill if @count < size
          @count -= size
          at += (value >> 4) + 1
        end
      end

      def bit = raw(1)

      def raw(size)
        return 0 if size.zero?

        fill if @count < size
        @count -= size
        (@held >> @count) & ((1 << size) - 1)
      end

      private

      # Some bytes more; after the end — ones, as the format wants.
      def fill
        taken = @bytes.byteslice(@at, 4).to_s
        raise IndexError if taken.empty? && (@ended = @ended.to_i + 1) > 2

        @at += 4
        @held = ((@held & ((1 << @count) - 1)) << 32) | taken.ljust(4, "\xFF".b).unpack1('N')
        @count += 32
      end
    end
  end
end
