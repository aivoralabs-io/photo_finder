# frozen_string_literal: true

require 'digest'
require 'json'
require 'securerandom'
require 'yaml'
require_relative 'photo_finder/version'

# Finds a free photo of a thing: a task in, the raw file of a picture out, always. See PhotoFinder::Finder.
#
#   PhotoFinder.find(see: 'cup of coffee')                          # => PhotoFinder::Result
#   PhotoFinder.find({ see: 'cup of coffee' }, out: 'photos')       # and writes photos/<ident>.jpg with photos/<ident>.yml
#   PhotoFinder.find('tasks/cup.yml', out: 'photos')
module PhotoFinder
  class Error < StandardError; end

  # The task says what cannot be done: an unknown word, nothing to look for.
  class TaskError < Error; end

  # A bank or a host does not answer now: the same request may do later. wait: the seconds till there is room, when a limit
  # is all that is in the way; nil — nobody knows.
  class Busy < Error
    attr_reader :wait

    def initialize(message = nil, wait: nil)
      @wait = wait
      super(message)
    end
  end

  @lock = Mutex.new

  class << self
    # The settings: PhotoFinder.configure { |config| config.exclude = %w[...] }
    def config = @config || @lock.synchronize { @config ||= Configuration.new }

    def configure
      yield config
      config
    end

    # true — the pictures are looked at too, see Sight.
    def sight=(wanted)
      config.sight = wanted
    end

    # Back to the settings of the start.
    def reset!
      Banks.forget!
      @lock.synchronize { @config = nil }
    end

    # task: a Hash, a path of a YAML file, or the words given by name. used: photos no one like which may come, see Used.
    # spares: candidates of a search before, tried first.
    # patience: seconds to wait for the limits of the banks before a gradient; the block is told of each wait.
    # convert: :webp, or { to: :webp, width: 1600, quality: 82 } — the photo is converted too, the raw file is in result.raw;
    # without it, and without convert in the task, the file is as the bank gave it. See Convert.
    def find(task = nil, out: nil, used: nil, spares: [], patience: 0, convert: nil, **words)
      task = Task.read(task || words)
      convert = Convert.told(convert) || task.convert
      finder = Finder.new(task, used: used)
      ends = now + patience
      until (result = finder.call(spares: spares, patience: ends - now))
        yield finder.wait if block_given?
        sleep(finder.wait)
      end
      given(result) do
        made = Convert.result(result, convert)
        made.write(out) if out
        made
      end
    end

    # Whatever is done with a photo found before it is given back: when it fails, the source the photo is of is told.
    def given(result)
      yield
    rescue StandardError
      config.sources.released(result.about)
      raise
    end

    # The bytes of the small copy of a candidate, from its source or from its bank; nil — there is none.
    def small(photo) = Finder.small(photo)

    # The photos find would try, the best first, without a download: Photo with its score and, where the bank has one, a thumb.
    # Raises Busy when there are none because the banks do not answer.
    def candidates(task = nil, count: 9, used: nil, **words)
      Finder.new(Task.read(task || words), used: used).candidates(count)
    end

    # Another photo instead of one that a person does not like: its spares first, then a new search; those shown before do not
    # come again. photo: a Result, or the path of the picture that find wrote — then the new one is written in its place. When
    # there is no other, a gradient is given back and the file stays as it was.
    def another(photo, used: nil)
      about, folder = photo.is_a?(Result) ? [photo.about, nil] : Result.about(photo)
      task = Task.new(about['task']).without([Photo.of(about).name])
      result = Finder.new(task, used: used).call(spares: Array(about['spares']))
      result = given(result) do
        made = Convert.result(result, about['converted'] || task.convert)
        made.write(folder) if folder && !made.placeholder?
        made
      end
      config.sources.released(about) unless result.placeholder?
      result
    end

    # So many different photos of one thing, or one of each scene: an Array of Result. See Many.
    #   PhotoFinder.find_many(see: 'coffee', count: 15)
    #   PhotoFinder.find_many(see: 'coffee', scenes: ['coffee beans in a sack', 'barista pouring milk'])
    def find_many(task = nil, count: nil, scenes: [], out: nil, used: nil, patience: 0, convert: nil, **words)
      results = Many.new(Task.read(task || words), count: count, scenes: scenes, used: used, patience: patience,
                                                   convert: convert).call
      results.each { |one| given(one) { one.write(out) } } if out
      results
    end

    # Every task of a folder.
    def find_all(folder, out:, **) = Batch.new(folder, out: out, **).call

    # A smaller picture of a file for a site: photo — the bytes, the path of a file or a Result; out: a folder to write it to,
    # with the .yml of the photo. Gives bytes, extension, width, height and, with out, path. See Convert.
    #   PhotoFinder.convert(bytes, to: :webp, width: 1600, quality: 78).bytes
    def convert(photo, out: nil, **settings)
      if photo.is_a?(Result)
        made = Convert.new(settings).call((photo.raw || photo).body)
        made.path = Convert.result(photo, settings).write(out) if out
        return made
      end
      path = photo.bytesize < 4096 && !photo.b.include?("\0") && File.file?(photo)
      return Convert.file(photo, settings, out) if path && out
      raise TaskError, 'convert: out: needs the path of a file or a Result' if out

      Convert.new(settings).call(path ? File.binread(photo) : photo)
    end

    # Every new or changed picture of a folder, into another one: an Array of ConvertAll::Done.
    def convert_all(folder, out:, **) = ConvertAll.new(folder, out: out, **).call

    # Whether there is libvips or cwebp here.
    def can_convert? = !Convert.tool.nil?

    # Tries a source of your own: { faults: [text], photos: [Photo] }, see SourceCheck.
    #   PhotoFinder.check_source(MySource.new, see: 'cup')[:faults]
    def check_source(source, hooks: false, **task) = SourceCheck.new(source, task, hooks: hooks).call

    # The sources and the banks in the order they are asked.
    def banks = Banks.all

    # What is known of each bank without asking it, no value of a key in it:
    # { key: :pixabay, title: 'Pixabay', state: 'on' | 'no key' | 'off' | 'closed: …' | 'resting until … UTC, …', needs: names of
    # the keys, missing: those it has not got, last: its last answer }
    def states = banks.map(&:state)

    def log(level, text) = config.logger&.public_send(level, "photo_finder: #{text}")

    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end

require_relative 'photo_finder/store'
require_relative 'photo_finder/look'
require_relative 'photo_finder/key_store'
require_relative 'photo_finder/keys'
require_relative 'photo_finder/texts'
require_relative 'photo_finder/guard'
require_relative 'photo_finder/words'
require_relative 'photo_finder/countries'
require_relative 'photo_finder/convert'
require_relative 'photo_finder/convert_all'
require_relative 'photo_finder/task'
require_relative 'photo_finder/picture'
require_relative 'photo_finder/gradient'
require_relative 'photo_finder/http'
require_relative 'photo_finder/rests'
require_relative 'photo_finder/photo'
require_relative 'photo_finder/used'
require_relative 'photo_finder/banks'
require_relative 'photo_finder/source'
require_relative 'photo_finder/sources'
require_relative 'photo_finder/configuration'
require_relative 'photo_finder/result'
require_relative 'photo_finder/judge'
require_relative 'photo_finder/looking'
require_relative 'photo_finder/at_home'
require_relative 'photo_finder/finder'
require_relative 'photo_finder/source_check'
require_relative 'photo_finder/batch'
require_relative 'photo_finder/many'
require_relative 'photo_finder/engine' if defined?(Rails::Engine)
