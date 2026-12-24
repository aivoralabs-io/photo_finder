# frozen_string_literal: true

require 'fileutils'
require 'open3'
require 'tmpdir'

module PhotoFinder
  # Makes a small WebP (or JPEG, PNG, AVIF) of a file, for a site. A step of its own: finding gives the raw file, and only who
  # asks for it gets this one. It is made by libvips with the gem ruby-vips, or by the command cwebp; neither is needed for
  # finding.
  #
  # Never larger than the raw one; the proportions stay, unless both sides and crop are told; turned as the camera says, in
  # sRGB, without what the camera and the author wrote into it (EXIF, the place).
  class Convert
    class Missing < Error; end

    FROM = %w[jpg png webp gif tiff].freeze
    TO = %w[webp jpg png avif].freeze
    USUAL = { 'to' => 'webp', 'width' => 1600, 'height' => nil, 'quality' => 82, 'crop' => false }.freeze
    LARGEST = 10_000
    # a small file may unfold into a picture that takes all the memory
    PIXELS = 100_000_000
    HOW = 'to convert pictures install libvips (Debian, Ubuntu: apt install libvips42; Alpine: apk add vips; ' \
          'macOS: brew install vips) and the gem ruby-vips; or the command cwebp (webp, libwebp-tools, brew install webp)'

    Done = Struct.new(:bytes, :extension, :width, :height, :path, keyword_init: true)

    class << self
      # The settings of one: :webp, 'webp', true or { to:, width:, height:, quality:, crop: } => a full Hash; nil — not wanted.
      def told(value)
        return if value.nil? || value == false

        value = { 'to' => value.to_s } if value.is_a?(String) || value.is_a?(Symbol)
        value = {} if value == true
        raise TaskError, "convert: not understood: #{value.inspect}" unless value.is_a?(Hash)

        value = USUAL.merge(value.transform_keys(&:to_s).compact)
        check!(value)
        value
      end

      # :vips, :cwebp or nil — nothing here can do it.
      def tool
        return @tool if @tool

        @tool = vips? ? :vips : (:cwebp if cwebp?)
      end

      def forget! = @tool = nil

      # The result with the file made smaller, the raw one beside it. When it cannot be, the raw one stays, and about['convert']
      # tells why.
      def result(result, settings)
        told = told(settings) or return result
        made = new(told).call(result.raw ? result.raw.body : result.body)
        about = result.about.except('convert').merge('width' => made.width, 'height' => made.height,
                                                     'bytes' => made.bytes.bytesize, 'converted' => told.compact)
        Result.new(ident: result.ident, body: made.bytes, extension: made.extension, about: about,
                   raw: result.raw || Raw.new(result.body, result.extension))
      rescue TaskError
        raise
      rescue Error => e
        PhotoFinder.log(:warn, "#{result.ident}: stays as it is: #{e.message}")
        result.about['convert'] = e.message
        result
      end

      # A file by its path, with what stands in the .yml beside it.
      def file(path, settings, out)
        made = new(settings).call(File.binread(path))
        base = File.join(File.expand_path(out || File.dirname(path)), File.basename(path, '.*'))
        made.path = "#{base}.#{made.extension}"
        raise Error, "#{path}: give another folder for the picture made of it" if made.path == File.expand_path(path)

        FileUtils.mkdir_p(File.dirname(base))
        Result.whole(made.path, made.bytes)
        about(path, made, settings)&.then { Result.whole("#{base}.yml", YAML.dump(_1)) }
        made
      end

      private

      def about(path, made, settings)
        file = "#{path.delete_suffix(File.extname(path))}.yml"
        told = YAML.safe_load_file(file) if File.file?(file)
        return unless told.is_a?(Hash)

        told.merge('file' => File.basename(made.path), 'width' => made.width, 'height' => made.height,
                   'bytes' => made.bytes.bytesize, 'raw' => File.basename(path), 'converted' => told(settings).compact)
      rescue Psych::Exception
        nil
      end

      def check!(value)
        unknown = value.keys - USUAL.keys
        raise TaskError, "convert: unknown: #{unknown.join(', ')}. Known: #{USUAL.keys.join(', ')}" if unknown.any?

        value['to'] = value['to'].to_s.sub('jpeg', 'jpg')
        raise TaskError, "convert: to #{TO.join(', ')}" unless TO.include?(value['to'])
        raise TaskError, 'convert: quality from 1 to 100' unless value['quality'].is_a?(Integer) && value['quality'].between?(1,
                                                                                                                              100)

        sides = value.values_at('width', 'height').compact
        return if sides.any? && sides.all? { _1.is_a?(Integer) && _1.between?(1, LARGEST) }

        raise TaskError, "convert: a side from 1 to #{LARGEST}"
      end

      def vips?
        require 'vips'
        true
      rescue LoadError
        false
      end

      def cwebp? = ENV['PATH'].to_s.split(File::PATH_SEPARATOR).any? { |folder| File.executable?(File.join(folder, 'cwebp')) }
    end

    def initialize(settings)
      @told = Convert.told(settings) || USUAL
      @tool = Convert.tool or raise Missing, HOW
      raise Missing, "cwebp makes only WebP; #{HOW}" if @tool == :cwebp && @told['to'] != 'webp'
    end

    # bytes in, Done out; Error — this file cannot be converted.
    def call(bytes)
      bytes = bytes.b
      width, height = size(bytes)
      raise Error, 'not a picture that can be converted' unless width
      raise Error, "#{width}x#{height}: too large to be converted" if width * height > PIXELS

      made = @tool == :vips ? by_vips(bytes) : by_cwebp(bytes, width, height)
      Done.new(bytes: made[0], extension: @told['to'], width: made[1], height: made[2])
    end

    private

    # By the first bytes, before any library sees the file.
    def size(bytes)
      if bytes.start_with?("II*\0".b, "MM\0*".b)
        @tool == :vips ? Vips::Image.new_from_buffer(bytes, '').then { [_1.width, _1.height] } : nil
      elsif (picture = Picture.read(bytes)) && FROM.include?(picture.extension)
        raise Error, 'a broken file' unless picture.whole?

        [picture.width, picture.height]
      end
    rescue StandardError
      raise Error, 'a broken file'
    end

    def by_vips(bytes)
      told = { size: :down, height: @told['height'] || (LARGEST * 10), export_profile: 'srgb', fail_on: :error }
      told[:crop] = :attention if crop?
      image = Vips::Image.thumbnail_buffer(bytes, @told['width'] || (LARGEST * 10), **told)
      image = image.flatten(background: 255) if @told['to'] == 'jpg' && image.has_alpha?
      settings = { strip: true }
      settings[:Q] = @told['quality'] unless @told['to'] == 'png'
      made = image.write_to_buffer(".#{@told['to']}", **settings)
      [made, image.width, image.height]
    rescue Vips::Error
      raise Error, 'a broken file'
    end

    def crop? = @told['crop'] && @told['width'] && @told['height']

    def by_cwebp(bytes, width, height)
      raise Error, 'it lies on its side, and only libvips can turn it' if Picture.read(bytes).orientation > 1

      Dir.mktmpdir do |folder|
        from, into = %w[from into.webp].map { File.join(folder, _1) }
        File.binwrite(from, bytes)
        said, status = Open3.capture2e('cwebp', '-quiet', '-q', @told['quality'].to_s, '-metadata', 'none',
                                       *fitted(width, height), from, '-o', into)
        PhotoFinder.log(:info, "cwebp: #{said.lines.first}") unless status.success?
        raise Error, 'cwebp could not convert the file' unless status.success?

        made = File.binread(into)
        picture = Picture.read(made)
        [made, picture.width, picture.height]
      end
    end

    # cwebp cuts first and makes it smaller then.
    def fitted(width, height)
      wanted = @told.values_at('width', 'height')
      return smaller(width, height, wanted) unless crop?

      scale = [width / wanted[0].to_f, height / wanted[1].to_f].min
      sides = wanted.map { [(_1 * scale).round, 1].max }.zip([width, height]).map(&:min)
      ['-crop', (width - sides[0]) / 2, (height - sides[1]) / 2, *sides, *smaller(*sides, wanted)].map(&:to_s)
    end

    def smaller(width, height, wanted)
      scale = [(wanted[0] || width) / width.to_f, (wanted[1] || height) / height.to_f, 1].min
      scale < 1 ? ['-resize', (width * scale).round.to_s, (height * scale).round.to_s] : []
    end
  end
end
