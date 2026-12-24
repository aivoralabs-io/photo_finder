# frozen_string_literal: true

module PhotoFinder
  # Every task of a folder (its *.yml, those of the folders inside too), a few at once. No two tasks get one photo. What was found
  # before stays; a gradient is tried again when a bank was down or off then, or with again: true.
  class Batch
    Done = Struct.new(:ident, :path, :result, :error, keyword_init: true)

    def initialize(folder, out:, threads: 4, again: false, &told)
      @folder = File.expand_path(folder)
      @out = File.expand_path(out)
      @threads = threads.clamp(1, 16)
      @again = again
      @told = told
      raise TaskError, "no such folder: #{folder}" unless File.directory?(@folder)
      raise TaskError, 'the photos need another folder than the tasks' if "#{@out}/".start_with?("#{@folder}/")
    end

    def call
      tasks = Dir[File.join(@folder, '**', '*.yml')].map { [_1.delete_prefix("#{@folder}/").delete_suffix('.yml'), _1] }
      @taken = Taken.new(tasks.filter_map { |ident, _| about(ident)&.fetch('page', nil) })
      queue = Queue.new
      tasks.reject { |ident, _| ready?(ident) }.each { queue << _1 }
      queue.close
      done = Queue.new
      Array.new([@threads, queue.size].min) { Thread.new { work(queue, done) } }.each(&:join)
      Array.new(done.size) { done.pop }.sort_by(&:ident)
    end

    private

    def work(queue, done)
      while (ident, path = queue.pop)
        one = Banks.wrapped { find(ident, path) }
        done << one
        @told&.call(one)
      end
    end

    def find(ident, path)
      result = Finder.new(Task.read(path, ident: ident), taken: @taken).call
      Done.new(ident: ident, path: result.write(@out), result: result)
    rescue Error, SystemCallError => e
      Done.new(ident: ident, error: e.message)
    end

    def ready?(ident)
      told = about(ident) or return false
      return false unless told['file'] && File.file?(File.join(@out, File.dirname(ident), told['file']))

      !told['placeholder'] || !(told['later'] || @again)
    end

    def about(ident)
      told = YAML.safe_load_file(File.join(@out, "#{ident}.yml"))
      told if told.is_a?(Hash)
    rescue SystemCallError, Psych::Exception
      nil
    end
  end
end
