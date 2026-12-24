# frozen_string_literal: true

module PhotoFinder
  # Many photos of one thing for one place, an article or a gallery, all different: no two alike, and each time the idea
  # farthest from those taken before. scenes: what to show in each, words or whole tasks; what they do not say is that of the
  # task. Without them, or when they are fewer than count, the thing itself is looked for.
  class Many
    THREADS = 4

    def initialize(task, count: nil, scenes: [], used: nil, patience: 0, convert: nil)
      @told = task.to_h
      @scenes = scenes.map { _1.is_a?(Hash) ? _1.transform_keys(&:to_s) : { 'see' => _1.to_s } }
      @count = count || @scenes.size
      raise TaskError, 'how many photos? count or scenes' unless @count.positive?

      @used = Used.of(used)
      @convert = convert
      @ends = PhotoFinder.now + patience
    end

    # So many results, in the order of the scenes; one that was not found is a gradient, as ever.
    def call
      tasks = Array.new(@count) do |i|
        Task.new(@told.merge(@scenes[i] || {}, 'ident' => "#{@told['ident']}-#{(i + 1).to_s.rjust(2, '0')}"))
      end
      scenes, rest = tasks.partition.with_index { |_, i| @scenes[i] }
      # of the same words one after another: each is to be unlike those before
      at_once(scenes) + rest.map { find(_1) }
    end

    private

    def at_once(tasks)
      queue = tasks.each_with_index.to_a
      lock = Mutex.new
      found = Array.new(tasks.size)
      Array.new([THREADS, tasks.size].min) do
        Thread.new do
          while (task, i = lock.synchronize { queue.shift })
            found[i] = Banks.wrapped { find(task) }
          end
        end
      end.each(&:join)
      found
    end

    def find(task) = PhotoFinder.find(task, used: @used, patience: [@ends - PhotoFinder.now, 0].max, convert: @convert)
  end
end
