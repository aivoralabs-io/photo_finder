# frozen_string_literal: true

require 'digest'
require 'fileutils'

module PhotoFinder
  # Looks whether a photo shows what is asked, by a small open model that compares pictures with words (SigLIP base, Apache 2.0),
  # on the processor of this computer: nothing is sent anywhere. Off until it is wanted:
  #
  #   PhotoFinder.sight = true
  #
  # Then the gems onnxruntime and tokenizers are installed, unless Bundler keeps the gems of the application, and the model is
  # fetched once, 213 MB, into config.models. All at once, for an image of Docker too: photo_finder sight
  #
  # One of your own may be given instead: an object with picture(bytes) and words(text), each of them a unit vector (an Array of
  # numbers) or nil; how near the two are is their product.
  class Sight
    NAME = 'siglip-base-patch16-224'
    COMMIT = '4649052661e53c7000355844105f8a1792088239'
    SOURCE = "https://huggingface.co/Xenova/#{NAME}/resolve/#{COMMIT}/".freeze
    # the size and the SHA-256 of each file
    FILES = {
      'config.json' => [457, 'e6de71291f181b0b81adc93098787bb4597a79dc18f59737feda8f41671fb6a2'],
      'preprocessor_config.json' => [368, '21ee046a8a52a65e5f9c177bf840bfb39ea66c9c54cf2760630efd58e0a3ec80'],
      'special_tokens_map.json' => [406, '22f82d1c19654c9552ff1368c2c236ebb34f457dbdbc7510d304cebfeb96f3bf'],
      'tokenizer.json' => [2_398_744, '4a17c975210be5ab4c36b47d8dae4eefb866dbfb1e676e394aad85dc30a3ae08'],
      'tokenizer_config.json' => [739, '9a38d3c6b5e26fe5dcc607eda95e38d78d30d9291835bb9e8116e8174c1d4ba2'],
      'onnx/text_model_quantized.onnx' => [111_475_220, 'ad0329b1f35acc66d8953ff2559ce358da8eb0a7011794cf951523d63a4dbce2'],
      'onnx/vision_model_quantized.onnx' => [99_499_129, 'ef14a954f3d57e1806666432bd9785004c1dc27100aa260eee0cb0f10a5de058']
    }.freeze
    # the last tokenizers for Ruby 3.2 is an older one
    GEMS = { 'onnxruntime' => '0.11.9', 'tokenizers' => RUBY_VERSION < '3.3' ? '0.6.4' : '0.7.0' }.freeze
    # seconds for one file of the model
    FETCH = 1800

    # a picture nearer to the words than that shows them; under the other one it shows something else
    SHOWS = 0.085
    OTHER = 0.03
    # two pictures so near to each other are of one idea
    ALIKE = 0.92
    # what a photo may not be nearer to than to the words
    DRAWN = ['an engraving', 'a drawing', 'a painting', 'an old black and white photograph', 'a scanned page of a book'].freeze

    @lock = Mutex.new

    class << self
      # The one of this process, or nil while it is not there: the search goes on by tags. What is on the disk is taken at once,
      # what is not is fetched beside.
      def ready
        return @one if @one
        return if @failed

        @lock.synchronize do
          next if @one || @failed || @coming&.alive?

          whole?(folder) ? made : @coming = Thread.new { made }
        end
        @one
      end

      # Fetches and installs all that is missing, and waits for it.
      def prepare!
        gems!
        fetch!(folder)
        @lock.synchronize { @one ||= new(folder) }
      end

      def forget! = @lock.synchronize { @one = @failed = @coming = nil }

      def folder = File.join(PhotoFinder.config.models, NAME)

      # By the sizes; the sums are looked at when a file is fetched.
      def whole?(folder) = FILES.all? { |name, (size, _)| File.size?(File.join(folder, name)) == size }

      def near(one, other)
        sum = 0.0
        i = 0
        while i < one.size
          sum += one[i] * other[i]
          i += 1
        end
        sum
      end

      def alike?(one, other) = !one.nil? && !other.nil? && near(one, other) >= ALIKE

      private

      def made
        gems!
        fetch!(folder)
        @one = new(folder)
      rescue StandardError, LoadError => e
        @failed = true
        PhotoFinder.log(:warn, "without the sight, by tags only: #{e.is_a?(Error) ? e.message : e.class}")
        nil
      end

      def gems!
        GEMS.each do |name, version|
          require name
        rescue LoadError
          if bundled?
            raise Error,
                  'the gems onnxruntime and tokenizers are not in the bundle, run: bundle exec photo_finder sight'
          end

          PhotoFinder.log(:warn, "the sight needs the gem #{name} #{version}, it is being installed")
          Gem.install(name, version)
          # the list of the gems was read before
          Gem.refresh
          gem(name, version)
          require name
        end
        require_relative 'squeeze'
      end

      def bundled? = ENV.key?('BUNDLE_GEMFILE')

      # One process at a time; whoever waited finds the files there.
      def fetch!(folder)
        return if whole?(folder)

        FileUtils.mkdir_p(folder)
        File.open("#{folder}.lock", File::RDWR | File::CREAT) do |lock|
          lock.flock(File::LOCK_EX)
          left = FILES.reject { |name, (size, _)| File.size?(File.join(folder, name)) == size }
          next if left.empty?

          size = left.values.sum(&:first) / 1_000_000
          PhotoFinder.log(:warn, "the model of the sight is fetched once: #{size} MB from #{SOURCE} to #{folder}")
          left.each { |name, (bytes, sum)| fetch(name, File.join(folder, name), bytes, sum) }
        end
      end

      # Written beside and renamed when it is whole and the very one.
      def fetch(name, path, size, sum)
        FileUtils.mkdir_p(File.dirname(path))
        part = "#{path}.part"
        response = File.open(part, 'wb') do |file|
          Http.follow(SOURCE + name, headers: { 'Accept' => '*/*' }, max_bytes: size, within: FETCH, into: file)
        end
        raise Error, "#{name}: #{response.status}" unless response.success?
        raise Error, "#{name}: not the file that was expected, thrown away" unless Digest::SHA256.file(part).hexdigest == sum

        File.rename(part, path)
      rescue *Http::FAILURES => e
        raise Error, "#{name}: #{e.class}"
      ensure
        FileUtils.rm_f(part)
      end
    end

    # the model reads so many pieces of words, the rest is filled with the last one
    LENGTH = 64
    FILL = 1

    def initialize(folder)
      # threads that wait for one another must sleep: turning idle they take twice the time of the processor
      threads = { intra_op_num_threads: PhotoFinder.config.sight_threads,
                  session_config_entries: { 'session.intra_op.allow_spinning' => '0' } }
      @eye = OnnxRuntime::Model.new(File.join(folder, 'onnx/vision_model_quantized.onnx'), **threads)
      @reader = OnnxRuntime::Model.new(File.join(folder, 'onnx/text_model_quantized.onnx'), **threads)
      @pieces = Tokenizers.from_file(File.join(folder, 'tokenizer.json'))
      @squeeze = Squeeze.new
      @read = {}
      @lock = Mutex.new
    end

    # The vector of a picture; nil — not a JPEG we can read.
    def picture(bytes)
      dots = @squeeze.call(bytes) or return
      unit(@eye.predict({ 'pixel_values' => dots }, output_names: ['pooler_output']))
    end

    def words(text)
      @lock.synchronize { @read[text] } || begin
        pieces = @pieces.encode("this is a photo of #{text.downcase}.").ids.first(LENGTH)
        pieces += [FILL] * (LENGTH - pieces.size)
        vector = unit(@reader.predict({ 'input_ids' => [pieces] }, output_names: ['pooler_output']))
        @lock.synchronize { @read[text] = vector }
      end
    end

    private

    def unit(answer)
      vector = answer['pooler_output'].first
      length = Math.sqrt(vector.sum { _1 * _1 })
      vector.map { _1 / length }
    end
  end
end
