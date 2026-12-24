# frozen_string_literal: true

require 'optparse'
require_relative '../photo_finder'
require_relative 'env_file'

module PhotoFinder
  # The command photo_finder.
  class CLI
    HELP = <<~TEXT
      photo_finder finds free photos: a task in, the raw file of a picture out, always.

        photo_finder find --see "cup of coffee" --out photos
        photo_finder find tasks/cup.yml --out photos
        photo_finder find tasks --out photos
        photo_finder another photos/cup.jpg    another photo instead of this one

      photo_finder find --help tells of the options.
    TEXT

    # Where the answers of the banks are kept between the runs.
    def self.folder = File.join(ENV.fetch('XDG_CACHE_HOME') { File.join(Dir.home, '.cache') }, 'photo_finder')

    def initialize(out: $stdout, err: $stderr)
      @out = out
      @err = err
    end

    # The code of the exit: 0 — done; 1 — something was not; 2 — the command is not understood.
    def run(args)
      args = args.dup
      case (command = args.shift)
      when 'find' then find(args)
      when 'another' then another(args)
      when '--version', '-v' then say(VERSION)
      when nil, 'help', '--help', '-h' then say(HELP)
      else wrong("no command #{command}")
      end
    rescue OptionParser::ParseError, TaskError => e
      wrong(e.message)
    rescue Error, SystemCallError => e
      @err.puts(e.message)
      1
    end

    private

    def say(text)
      @out.puts(text)
      0
    end

    def wrong(text)
      @err.puts(text, 'photo_finder help')
      2
    end

    def find(args)
      told = { out: 'photos', words: {}, threads: 4 }
      parser = options(told)
      parser.parse!(args)
      return say(parser.help) if told[:help]
      return wrong('what to find? A task, a folder of tasks or --see') unless args.size == (told[:words].empty? ? 1 : 0)

      prepare!(told)
      from = args.first
      return find_all(from, told) if from && File.directory?(from)

      result = PhotoFinder.find(from || told[:words])
      line(result.ident, result.write(told[:out]), result)
      0
    end

    def another(args)
      told = {}
      parser = OptionParser.new do |all|
        all.banner = 'photo_finder another <picture> [<picture>…] [options]'
        all.on('--env FILE', 'a file with the keys, NAME=value') { told[:env] = _1 }
        all.on('-h', '--help') { told[:help] = true }
      end
      parser.parse!(args)
      return say(parser.help) if told[:help]
      return wrong('another instead of which picture?') if args.empty?

      prepare!(told)
      args.map { another?(_1) }.all? ? 0 : 1
    end

    def another?(path)
      result = PhotoFinder.another(path)
      if result.placeholder?
        @err.puts("#{path}: stays, there is no other (#{result.about['reason']})")
        return false
      end
      line(result.ident, path, result)
      true
    end

    def options(told)
      OptionParser.new do |all|
        all.banner = 'photo_finder find <task.yml or a folder of tasks> [options]'
        all.on('--see WORDS', 'what must be seen, in English, instead of a file') { told[:words]['see'] = _1 }
        all.on('--not WORDS', Array, 'what must not be there: jug,teapot') { told[:words]['not'] = _1 }
        all.on('--shape SHAPE', Task::SHAPES.keys, Task::SHAPES.keys.join(' | ')) { told[:words]['shape'] = _1 }
        all.on('--min-width PIXELS', Integer) { told[:words]['min_width'] = _1 }
        all.on('--credit', 'let in photos whose author must be named') { told[:words]['credit'] = true }
        all.on('--out FOLDER', 'where the photos go (photos)') { told[:out] = _1 }
        all.on('--env FILE', 'a file with the keys, NAME=value') { told[:env] = _1 }
        all.on('--exclude WORDS', Array, 'words no photo may have in its title or tags') { told[:exclude] = _1 }
        all.on('--threads NUMBER', Integer, 'tasks at once (4)') { told[:threads] = _1 }
        all.on('--again', 'look again for what got a gradient before') { told[:again] = true }
        all.on('--verbose', 'tell what each bank answered') { told[:verbose] = true }
        all.on('-h', '--help') { told[:help] = true }
      end
    end

    def prepare!(told)
      config = PhotoFinder.config
      config.folder ||= self.class.folder
      config.keys = EnvFile.read(told[:env], Banks.names).merge(config.keys) if told[:env]
      config.exclude += told[:exclude] if told[:exclude]
      config.logger.level = Logger::INFO if told[:verbose]
    end

    def find_all(folder, told)
      lock = Mutex.new
      done = Batch.new(folder, out: told[:out], threads: told[:threads], again: told[:again]) do |one|
        lock.synchronize { one.error ? @err.puts("#{one.ident}: #{one.error}") : line(one.ident, one.path, one.result) }
      end.call
      failed = done.count(&:error)
      gradients = done.count { _1.result&.placeholder? }
      @out.puts("photos: #{done.size - failed - gradients}, gradients: #{gradients}, failed: #{failed}")
      failed.zero? ? 0 : 1
    end

    def line(ident, path, result)
      about = result.about
      told = if result.placeholder?
               "a gradient: #{about['reason']}"
             else
               about.values_at('bank', 'licence',
                               'page').compact.join(', ')
             end
      @out.puts("#{ident}: #{path} (#{told})")
    end
  end
end
