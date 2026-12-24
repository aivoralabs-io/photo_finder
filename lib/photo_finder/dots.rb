# frozen_string_literal: true

require_relative 'look'

module PhotoFinder
  # The waves a JPEG is written by, for the sight, which turns them into dots (see Squeeze). Read without a library: a copy of
  # 340 dots takes some hundredths of a second.
  class Dots < Look
    # the order in which the waves are written
    ORDER = (0..14).flat_map do |sum|
      line = (0..7).filter_map { |row| (row * 8) + sum - row if (sum - row).between?(0, 7) }
      sum.even? ? line.reverse : line
    end.freeze

    # Of each part — light, blue, red: { waves:, quant:, height:, width: }; nil — it cannot be read.
    def parts
      return unless @parts && [1, 3].include?(@parts.size)

      @parts.map do |part|
        quant = Array.new(64)
        ORDER.each_with_index { |place, i| quant[place] = @quants[part.quant][i] }
        { waves: part.means.each_slice(stride(part)).to_a, quant: quant,
          height: (@height * part.down / @parts.map(&:down).max.to_f).ceil,
          width: (@width * part.across / @parts.map(&:across).max.to_f).ceil }
      end
    end

    private

    # All the scans are wanted, not the first ones that have the means.
    def enough? = false

    def quants(data)
      until data.empty?
        wide, id = data.getbyte(0).divmod(16)
        size = wide.zero? ? 64 : 128
        @quants[id] = data[1, size].unpack(wide.zero? ? 'C*' : 'n*')
        data = data[(size + 1)..]
      end
    end

    def frame(mark, data)
      super
      @parts.each { |part| part.means = Array.new(stride(part) * @down * part.down) { Array.new(64, 0) } }
    end

    def wanted?(_, _) = true
    # The squares of a row, with those outside of the picture.
    def stride(part) = @across * part.across

    def decode(pieces, parts, total, step, bounds)
      first, last, high, low = bounds
      alone = parts.one?
      width = (@width * parts.first.first.across / (8.0 * @parts.map(&:across).max)).ceil if alone
      pieces.each_with_index do |piece, number|
        @bits = Bits.new(piece)
        @run = 0
        before = Array.new(parts.size, 0)
        start = number * @restart
        (start...(@restart.zero? ? total : [start + @restart, total].min)).each do |unit|
          parts.each_with_index do |(part, means, rest), i|
            step[i].times do |block|
              at = alone ? (unit / width * stride(part)) + (unit % width) : place(part, unit, block)
              square = part.means[at]
              if first.zero?
                if high.zero?
                  before[i] += @bits.number(@bits.code(means) & 255)
                  square[0] = before[i] << low
                elsif @bits.bit == 1
                  square[0] |= 1 << low
                end
              end
              next if last.zero?

              high.zero? ? waves(square, rest, [first, 1].max, last, low) : finer(square, rest, first, last, low)
            end
          end
        end
      end
    end

    def waves(square, table, at, last, low)
      return @run -= 1 if @run.positive?

      while at <= last
        skipped, size = (@bits.code(table) & 255).divmod(16)
        if size.zero?
          if skipped < 15
            @run = (1 << skipped) - 1 + @bits.raw(skipped)
            return
          end
          at += 16
        else
          at += skipped
          square[ORDER[at]] = @bits.number(size) * (1 << low)
          at += 1
        end
      end
    end

    # One bit more to each wave there is, and new ones between them.
    def finer(square, table, at, last, low)
      one = 1 << low
      if @run.zero?
        while at <= last
          skipped, size = (@bits.code(table) & 255).divmod(16)
          fresh = @bits.bit == 1 ? one : -one if size.positive?
          if size.zero? && skipped < 15
            @run = (1 << skipped) + @bits.raw(skipped)
            break
          end
          while at <= last
            place = ORDER[at]
            if square[place].zero?
              break if skipped.zero?

              skipped -= 1
            else
              sharpen(square, place, one)
            end
            at += 1
          end
          square[ORDER[at]] = fresh if fresh && at <= last
          at += 1
        end
      end
      return unless @run.positive?

      at.upto(last) { |i| sharpen(square, ORDER[i], one) unless square[ORDER[i]].zero? }
      @run -= 1
    end

    def sharpen(square, place, one)
      return unless @bits.bit == 1 && square[place].abs.nobits?(one)

      square[place] += square[place].positive? ? one : -one
    end

    def place(part, unit, block)
      row, column = unit.divmod(@across)
      down, right = block.divmod(part.across)
      (((row * part.down) + down) * stride(part)) + (column * part.across) + right
    end
  end
end
