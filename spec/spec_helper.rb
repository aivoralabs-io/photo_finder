# frozen_string_literal: true

require 'fileutils'
require 'tmpdir'
require 'webmock/rspec'
require 'photo_finder/cli'

module Pictures
  # A folder of the example.
  attr_reader :folder

  # A JPEG by its form: a head of the size told and an end.
  def jpeg(width = 1500, height = 1000, turned: false)
    exif = "Exif\0\0MM\0*\0\0\0\x08\0\x01\x01\x12\0\x03\0\0\0\x01\0\x06\0\0\0\0\0\0".b
    camera = turned ? "\xFF\xE1".b + [exif.bytesize + 2].pack('n') + exif : ''.b
    "\xFF\xD8".b + camera + "\xFF\xC0".b + [11, 8, height, width, 1, 1, 0x11, 0].pack('nCnnC4') +
      "\xFF\xDA".b + [8, 1, 1, 0, 0, 63, 0].pack('nC6') + ('dots' * 50) + "\xFF\xD9".b
  end

  # A real JPEG of squares of 8 dots; the block gives [light, blue, red] of each, 0 to 255, 128 — no colour.
  def painted(across = 40, down = 26)
    before = [0, 0, 0]
    bits = Array.new(across * down) do |i|
      yield(i % across, i / across).each_with_index.map do |value, part|
        step = value - 128 - before[part]
        before[part] = value - 128
        size = step.abs.bit_length
        told = step.negative? ? step + (1 << size) - 1 : step
        "#{size.to_s(2).rjust(4, '0')}#{told.to_s(2).rjust(size, '0') if size.positive?}00"
      end
    end.join
    dots = [bits.ljust((bits.size + 7) / 8 * 8, '1')].pack('B*').gsub("\xFF".b, "\xFF\0".b)
    piece = ->(mark, data) { [0xFF, mark, data.bytesize + 2].pack('CCn') + data }
    parts = [1, 2, 3]
    "\xFF\xD8".b + piece.call(0xDB, ([0] + ([8] * 64)).pack('C*')) +
      piece.call(0xC0, [8, down * 8, across * 8, 3, *parts.flat_map { [_1, 0x11, 0] }].pack('CnnC*')) +
      piece.call(0xC4, ([0, 0, 0, 0, 12] + ([0] * 12) + (0..11).to_a).pack('C*')) +
      piece.call(0xC4, ([0x10, 0, 1] + ([0] * 15)).pack('C*')) +
      piece.call(0xDA, [3, *parts.flat_map { [_1, 0] }, 0, 63, 0].pack('C*')) + dots + "\xFF\xD9".b
  end

  # A picture of its own for every seed, in colour or not.
  def scene(seed, grey: false)
    any = Random.new(seed)
    light = Array.new(5) { Array.new(5) { any.rand(20..235) } }
    painted { |x, y| [light[y / 6][x / 8], *(grey ? [128, 128] : [90 + (x * 2), 160 - (y * 2)])] }
  end

  # The small copy of a photo of Pixabay.
  def small(name, body) = stub_request(:get, "https://pixabay.com/get/#{name}_340.jpg").to_return(body: body)

  def answers(address, body, **) = stub_request(:get, address).to_return(body: body.to_json, **)

  # An answer of Pixabay: name => tags.
  def hits(**photos)
    rows = photos.map do |name, tags|
      { imageWidth: 6000, imageHeight: 4000, user: name.to_s, pageURL: "https://pixabay.com/photos/#{name}/", tags: tags,
        webformatURL: "https://pixabay.com/get/#{name}_640.jpg", largeImageURL: "https://pixabay.com/get/#{name}.jpg" }
    end
    { hits: rows }
  end

  def pixabay = %r{\Ahttps://pixabay\.com/api/}

  def file(name, body = jpeg(1280, 853), **) = stub_request(:get, "https://pixabay.com/get/#{name}.jpg").to_return(body: body, **)

  def keys(**told) = PhotoFinder.config.keys = told.transform_keys(&:to_s)
end

RSpec::Matchers.define_negated_matcher :not_eq, :eq
RSpec::Matchers.define_negated_matcher :not_include, :include
RSpec::Matchers.define_negated_matcher :not_be_later, :be_later

RSpec.configure do |config|
  config.include Pictures
  config.disable_monkey_patching!
  config.order = :random

  config.around do |example|
    before = ENV.to_h
    PhotoFinder::Banks.names.each { ENV.delete(_1) }
    PhotoFinder.reset!
    PhotoFinder.configure do |told|
      told.logger = nil
      told.pause = 0
      told.repeats = []
      told.resolver = ->(_host) { ['93.184.215.14'] }
    end
    WebMock.stub_request(:get, /_340\.jpg/).to_return(status: 404)
    Dir.mktmpdir do |folder|
      @folder = folder
      example.run
    end
  ensure
    ENV.replace(before)
    PhotoFinder.reset!
  end

  config.before { stub_request(:any, /./).to_return(status: 404) }
end
