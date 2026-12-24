# frozen_string_literal: true

require 'etc'

module PhotoFinder
  # Converts every picture of a folder, those of the folders inside too: only what is new or changed, several at once. The raw
  # files stay as they are; a broken one does not stop the others.
  class ConvertAll
    Done = Struct.new(:ident, :path, :made, :error, keyword_init: true)

    def initialize(folder, out:, threads: Etc.nprocessors, **settings, &told)
      @folder = File.expand_path(folder)
      @out = File.expand_path(out)
      @threads = threads.clamp(1, 32)
      @settings = Convert.told(settings)
      @told = told
      raise TaskError, "no such folder: #{folder}" unless File.directory?(@folder)
      raise TaskError, 'the pictures need another folder than the raw ones' if "#{@out}/".start_with?("#{@folder}/")

      Convert.new(@settings) # says at once when nothing here can do it
    end

    def call
      queue = Queue.new
      Dir[File.join(@folder, '**', "*.{#{Convert::FROM.join(',')},jpeg,tif}")].each { queue << _1 unless ready?(_1) }
      queue.close
      done = Queue.new
      Array.new([@threads, queue.size].min) { Thread.new { work(queue, done) } }.each(&:join)
      Array.new(done.size) { done.pop }.sort_by(&:ident)
    end

    private

    def work(queue, done)
      while (path = queue.pop)
        one = convert(path)
        done << one
        @told&.call(one)
      end
    end

    def convert(path)
      made = Convert.file(path, @settings, File.dirname(target(path)))
      Done.new(ident: ident(path), path: made.path, made: made)
    rescue Error, SystemCallError => e
      Done.new(ident: ident(path), error: e.message)
    end

    def ident(path) = path.delete_prefix("#{@folder}/").delete_suffix(File.extname(path))
    def target(path) = "#{File.join(@out, ident(path))}.#{@settings['to']}"

    # Made after the raw one was written, by the same settings.
    def ready?(path)
      made = target(path)
      return false unless File.file?(made) && File.mtime(made) >= File.mtime(path)

      told = "#{made.delete_suffix(File.extname(made))}.yml"
      !File.file?(told) || YAML.safe_load_file(told)&.fetch('converted', nil) == @settings.compact
    rescue Psych::Exception
      false
    end
  end
end
