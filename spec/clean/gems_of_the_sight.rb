# frozen_string_literal: true

# Whether the gems of the sight really install themselves and work: run by a clean Ruby, without Bundler, by the CI:
#
#   ruby -Ilib spec/clean/gems_of_the_sight.rb
#
# The model is not fetched.
require 'photo_finder'
require 'photo_finder/sight'

abort('run it without Bundler') if ENV.key?('BUNDLE_GEMFILE')
before = PhotoFinder::Sight::GEMS.keys.reject { Gem::Specification.find_all_by_name(_1).empty? }
abort("not a clean Ruby, it has #{before.join(', ')}") if before.any?

PhotoFinder::Sight.send(:gems!)
PhotoFinder::Sight::GEMS.each do |name, version|
  loaded = Gem.loaded_specs[name]&.version.to_s
  abort("#{name}: #{version} was expected, not #{loaded}") unless loaded == version
end
abort('no onnxruntime') unless defined?(OnnxRuntime::Model)
abort('no tokenizers') unless defined?(Tokenizers)

# a grey JPEG of 8 by 8 dots
jpeg = "\xFF\xD8".b + "\xFF\xDB".b + [67, 0, *([8] * 64)].pack('nC*') +
       "\xFF\xC0".b + [11, 8, 8, 8, 1, 1, 0x11, 0].pack('nCnnC4') +
       "\xFF\xC4".b + [20, 0, 1, *([0] * 15), 0].pack('nC*') + "\xFF\xC4".b + [20, 0x10, 1, *([0] * 15), 0].pack('nC*') +
       "\xFF\xDA".b + [8, 1, 1, 0, 0, 63, 0].pack('nC6') + "\x3F\xFF\xD9".b
dots = PhotoFinder::Squeeze.new.call(jpeg)&.to_ruby
abort('the picture is not read') unless dots&.first&.map { |part| [part.size, part.first.size] } == [[224, 224]] * 3
abort('the picture is read wrong') unless dots.flatten.all? { _1.abs < 0.01 }
warn('the gems of the sight are installed and work')
