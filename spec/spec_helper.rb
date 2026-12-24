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
