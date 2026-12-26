# frozen_string_literal: true

module PhotoFinder
  # Every task of a folder (its *.yml, those of the folders inside too), a few at once. No two get one photo, nor two alike.
  # What was found before stays; a gradient is tried again when a bank was down or off then, or with again: true. What found
  # only the limits of the banks in its way waits for the room, for patience seconds in all.
  class Batch
    # wait: the seconds this task waits before it is tried again; it comes once more then
    Done = Struct.new(:ident, :path, :result, :error, :wait, keyword_init: true)
    PATIENCE = 180

    def initialize(folder, out:, threads: 4, again: false, patience: PATIENCE, used: nil, convert: nil, &told)
      @folder = File.expand_path(folder)
      @out = File.expand_path(out)
      @threads = threads.clamp(1, 16)
      @again = again
      @patience = patience
      @used = Used.of(used)
      @convert = Convert.told(convert)
      @told = told
      raise TaskError, "no such folder: #{folder}" unless File.directory?(@folder)
      raise TaskError, 'the photos need another folder than the tasks' if "#{@out}/".start_with?("#{@folder}/")
    end

    def call
      tasks = Dir[File.join(@folder, '**', '*.yml')].map { [_1.delete_prefix("#{@folder}/").delete_suffix('.yml'), _1] }
      tasks.filter_map { about(_1.first) }.each { @used.add!(_1) }
      tasks = tasks.reject { |ident, _| ready?(ident) }
      @ends = PhotoFinder.now + @patience
      done = []
      until tasks.empty?
        waiting, ready = round(tasks).partition(&:wait)
        done.concat(ready)
        sleep(waiting.map(&:wait).min) if waiting.any?
        tasks = tasks.select { |ident, _| waiting.any? { _1.ident == ident } }
      end
      done.sort_by(&:ident)
    end

    private

    # Each of the tasks once, a few at the same time.
    def round(tasks)
      queue = Queue.new
      tasks.each { queue << _1 }
      queue.close
      done = Queue.new
      Array.new([@threads, queue.size].min) { Thread.new { work(queue, done) } }.each(&:join)
      Array.new(done.size) { done.pop }
    end

    def work(queue, done)
      while (ident, path = queue.pop)
        one = Banks.wrapped { find(ident, path) }
        done << one
        @told&.call(one)
      end
    end

    def find(ident, path)
      task = Task.read(path, ident: ident)
      finder = Finder.new(task, used: @used)
      result = finder.call(patience: @ends - PhotoFinder.now)
      return Done.new(ident: ident, wait: finder.wait) unless result

      PhotoFinder.given(result) do
        result = Convert.result(result, @convert || task.convert)
        Done.new(ident: ident, path: result.write(@out), result: result)
      end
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
