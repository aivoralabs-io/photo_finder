# frozen_string_literal: true

require_relative 'lib/photo_finder/version'

Gem::Specification.new do |spec|
  spec.name = 'photo_finder'
  spec.version = PhotoFinder::VERSION
  spec.authors = ['Aivora Labs']
  spec.email = ['aivoralabs-io@users.noreply.github.com']
  spec.summary = 'Finds a free photo of a thing in many banks at once and gives its raw file, always.'
  spec.description = 'A task says what must be seen, the shape and the size; Pixabay, Openverse, Wikimedia Commons, museums, ' \
                     'NASA and others are asked side by side, each photo is judged by its title and tags, its file is checked, ' \
                     'and its author, licence and page are written beside it. When nothing is found, a calm gradient is made. ' \
                     'Works without a single key. Plain Ruby.'
  spec.homepage = 'https://github.com/aivoralabs-io/photo_finder'
  spec.licenses = ['MIT']
  spec.required_ruby_version = '>= 3.2'
  spec.metadata = {
    'source_code_uri' => spec.homepage,
    'changelog_uri' => "#{spec.homepage}/blob/main/CHANGELOG.md",
    'bug_tracker_uri' => "#{spec.homepage}/issues",
    'rubygems_mfa_required' => 'true'
  }
  spec.files = Dir['lib/**/*.{rb,yml,html,css,js}'] + Dir['docs/*.md'] + %w[CHANGELOG.md LICENSE README.md]
  spec.bindir = 'exe'
  spec.executables = ['photo_finder']
  spec.add_dependency 'logger', '~> 1.5'
end
