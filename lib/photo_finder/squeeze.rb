# frozen_string_literal: true

require 'stringio'
require_relative 'dots'

module PhotoFinder
  # Turns the waves of a JPEG into dots and squeezes the picture into a square, as the model of the sight wants it. It is a small
  # model of its own, written here in the form of ONNX and run by the same onnxruntime: in Ruby it takes half a second. When
  # there is libvips it does the same some times faster, and reads PNG and WebP too.
  class Squeeze
    SIDE = 224
    # what each of the 64 waves of a square adds to its dots
    WAVES = Array.new(64) do |i|
      Array.new(64) do |dot|
        dot.divmod(8).zip(i.divmod(8)).map do |at, wave|
          Math.cos(((2 * at) + 1) * wave * Math::PI / 16) * (wave.zero? ? Math.sqrt(0.5) : 1) / 2
        end.inject(:*)
      end
    end.flatten.freeze
    # light, blue and red into red, green and blue
    COLOURS = [1, 0, 1.402, 1, -0.344136, -0.714136, 1, 1.772, 0].map { _1 / 127.5 }.freeze
    # the parts of a picture without colour
    NONE = { waves: [[Array.new(64, 0)]].freeze, quant: Array.new(64, 1).freeze, height: 8, width: 8 }.freeze

    def initialize
      @model = OnnxRuntime::Model.new(StringIO.new(Form.new.to_s), intra_op_num_threads: 1)
    end

    # The picture as a tensor of [1, 3, 224, 224], -1 to 1; nil — not one we can read.
    def call(bytes) = Convert.tool == :vips ? by_vips(bytes) : by_waves(bytes)

    private

    def by_vips(bytes)
      image = Vips::Image.thumbnail_buffer(bytes, SIDE, height: SIDE, size: :force).colourspace(:srgb)
      image = image.flatten(background: 255) if image.has_alpha?
      image = ((image.extract_band(0, n: 3) / 127.5) - 1).cast(:float).copy_memory
      tensor([1, 3, SIDE, SIDE], Array.new(3) { image[_1].write_to_memory }.join)
    rescue Vips::Error
      nil
    end

    def by_waves(bytes)
      parts = Dots.new(bytes).parts or return
      parts += [NONE, NONE] if parts.one?
      told = parts.each_with_index.with_object({}) do |(part, i), inputs|
        rows = part[:waves]
        inputs["waves#{i}"] = tensor([rows.size, rows.first.size, 64], rows.flatten.pack('e*'))
        inputs["quant#{i}"] = part[:quant]
        inputs["shape#{i}"] = [1, 1, rows.size * 8, rows.first.size * 8]
        inputs["size#{i}"] = [part[:height], part[:width]]
      end
      @model.predict(told, output_type: :ort_value)['dots']
    end

    # Given as bytes: an Array of 150 000 numbers is made and read by Ruby longer than the model thinks.
    def tensor(sides, bytes)
      OnnxRuntime::OrtValue.from_shape_and_type(sides, :float).tap { _1.data_ptr.write_bytes(bytes) }
    end

    # The file of the model: messages of protobuf, the number of a field and its value one after another.
    class Form
      FLOAT = 1
      WHOLE = 7

      def initialize
        @nodes = []
        @known = []
        @asked = []
      end

      def to_s
        known!
        3.times { part(_1) }
        node('Concat', %w[small0 small1 small2], 'three', axis: 1)
        node('Conv', %w[three colours], 'mixed')
        node('Clip', %w[mixed least most], 'dots')
        graph = { 1 => @nodes, 2 => ['squeeze'], 5 => @known, 11 => @asked, 12 => [told('dots', FLOAT, [1, 3, SIDE, SIDE])] }
        graph = graph.flat_map { |field, all| all.map { text(field, _1) } }.join
        number(1, 8) + text(7, graph) + text(8, text(1, '') + number(2, 18))
      end

      private

      def known!
        known('all', WAVES, [64, 64])
        known('colours', COLOURS, [3, 3, 1, 1])
        known('least', [-1], [])
        known('most', [1], [])
        { 'squares' => [0, 0, 8, 8], 'start' => [0, 0], 'axes' => [2, 3], 'square' => [1, 1, SIDE, SIDE] }.each do |name, values|
          known(name, values, [values.size], WHOLE)
        end
      end

      def part(i)
        @asked.push(told("waves#{i}", FLOAT, ["down#{i}", "across#{i}", 64]), told("quant#{i}", FLOAT, [64]),
                    told("shape#{i}", WHOLE, [4]), told("size#{i}", WHOLE, [2]))
        node('Mul', ["waves#{i}", "quant#{i}"], "whole#{i}")
        node('MatMul', ["whole#{i}", 'all'], "flat#{i}")
        node('Reshape', ["flat#{i}", 'squares'], "square#{i}")
        node('Transpose', ["square#{i}"], "row#{i}", perm: [0, 2, 1, 3])
        node('Reshape', ["row#{i}", "shape#{i}"], "plane#{i}")
        node('Slice', ["plane#{i}", 'start', "size#{i}", 'axes'], "picture#{i}")
        node('Resize', ["picture#{i}", '', '', 'square'], "small#{i}", mode: 'cubic', cubic_coeff_a: -0.5, antialias: 1)
      end

      def node(kind, from, into, **told)
        settings = told.map { |name, value| text(5, setting(name, value)) }
        @nodes << [*from.map { text(1, _1) }, text(2, into), text(4, kind), *settings].join
      end

      def setting(name, value)
        text(1, name.to_s) + case value
                             when Integer then number(3, value) + number(20, 2)
                             when Float then varint((2 << 3) | 5) + [value].pack('e') + number(20, 1)
                             when String then text(4, value) + number(20, 3)
                             else value.map { number(8, _1) }.join + number(20, 7)
                             end
      end

      def known(name, values, sides, kind = FLOAT)
        bytes = values.pack(kind == FLOAT ? 'e*' : 'q<*')
        @known << [*sides.map { number(1, _1) }, number(2, kind), text(8, name), text(9, bytes)].join
      end

      def told(name, kind, sides)
        shape = sides.map { |side| text(1, side.is_a?(String) ? text(2, side) : number(1, side)) }.join
        text(1, name) + text(2, text(1, number(1, kind) + text(2, shape)))
      end

      def number(field, value) = varint(field << 3) + varint(value)
      def text(field, value) = varint((field << 3) | 2) + varint(value.bytesize) + value.b

      def varint(value)
        bytes = []
        while value > 127
          bytes << ((value & 127) | 128)
          value >>= 7
        end
        (bytes << value).pack('C*')
      end
    end
  end
end
