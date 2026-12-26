# frozen_string_literal: true

require 'optparse'
require_relative '../photo_finder'

module PhotoFinder
  # The command photo_finder.
  class CLI
    HELP = <<~TEXT
      photo_finder finds free photos: a task in, the raw file of a picture out, always.

        photo_finder find --see "cup of coffee" --out photos
        photo_finder find tasks/cup.yml --out photos
        photo_finder find tasks --out photos
        photo_finder find --see coffee --count 15 --out photos    different photos of one thing
        photo_finder find tasks --out photos --webp               a WebP beside each raw file
        photo_finder convert photos --out webp --width 1600       smaller pictures of files there already
        photo_finder another photos/cup.jpg    another photo instead of this one
        photo_finder sight                     fetches all that --sight needs, 213 MB, and tries it
        photo_finder keys --env .env           a page in the browser that gathers the keys and tries each
        photo_finder banks                     which banks are on, and which keys they need
        photo_finder clean                     throws away what it kept here for more than a day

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
      when 'convert' then convert(args)
      when 'banks' then banks(args)
      when 'keys' then keys(args)
      when 'clean' then clean
      when 'sight' then sight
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
      told = { out: 'photos', words: {}, threads: 4, wait: Batch::PATIENCE }
      parser = options(told)
      parser.parse!(args)
      return say(parser.help) if told[:help]
      return wrong('what to find? A task, a folder of tasks or --see') unless args.size == (told[:words].empty? ? 1 : 0)

      prepare!(told)
      attention!
      from = args.first
      return find_all(from, told) if from && File.directory?(from)

      task = Task.read(from || told[:words])
      return find_many(task, told) if told[:count]

      result = PhotoFinder.find(task, patience: told[:wait], used: used(told), convert: told[:convert]) { waits(task.ident, _1) }
      line(result.ident, result.write(told[:out]), result)
      0
    end

    def find_many(task, told)
      results = PhotoFinder.find_many(task, count: told[:count], patience: told[:wait], used: used(told),
                                            convert: told[:convert])
      results.each { line(_1.ident, _1.write(told[:out]), _1) }
      results.any?(&:placeholder?) ? 1 : 0
    end

    def used(told) = (Used::Log.new(told[:used]) if told[:used])

    def waits(ident, seconds) = @err.puts("#{ident}: waits for the limits of the banks, #{seconds} s")

    def convert(args)
      told = { convert: {}, out: nil, threads: Etc.nprocessors }
      parser = OptionParser.new do |all|
        all.banner = 'photo_finder convert <picture or folder> --out <folder> [options]'
        all.on('--out FOLDER', 'where the pictures go; the raw files stay') { told[:out] = _1 }
        all.on('--to FORMAT', Convert::TO, "#{Convert::TO.join(' | ')} (webp)") { told[:convert][:to] = _1 }
        sizes(all, told)
        all.on('--height PIXELS', Integer) { told[:convert][:height] = _1 }
        all.on('--crop', 'cut to both sides') { told[:convert][:crop] = true }
        all.on('--threads NUMBER', Integer, 'pictures at once (the cores)') { told[:threads] = _1 }
        all.on('-h', '--help') { told[:help] = true }
      end
      parser.parse!(args)
      return say(parser.help) if told[:help]
      return wrong('convert which picture or folder, and where to: --out?') unless args.size == 1 && told[:out]

      done = converted(args.first, told)
      failed = done.count(&:error)
      @out.puts("pictures: #{done.size - failed}, failed: #{failed}, bytes: #{done.filter_map(&:made).sum { _1.bytes.bytesize }}")
      failed.zero? ? 0 : 1
    end

    def converted(from, told)
      unless File.directory?(from)
        made = PhotoFinder.convert(from, out: told[:out], **told[:convert]) if File.file?(from)
        raise TaskError, "no such file: #{from}" unless made

        return [ConvertAll::Done.new(ident: from, path: made.path, made: made).tap { shown(_1) }]
      end
      lock = Mutex.new
      ConvertAll.new(from, out: told[:out], threads: told[:threads], **told[:convert]) do |one|
        lock.synchronize do
          shown(one)
        end
      end.call
    end

    def shown(one)
      return @err.puts("#{one.ident}: #{one.error}") if one.error

      @out.puts("#{one.ident}: #{one.path} (#{one.made.width}x#{one.made.height}, #{one.made.bytes.bytesize / 1024} KB)")
    end

    def sizes(all, told)
      all.on('--width PIXELS', Integer, 'of the converted picture (1600)') { (told[:convert] ||= {})[:width] = _1 }
      all.on('--quality NUMBER', Integer, 'of the converted picture, 1 to 100 (82)') { (told[:convert] ||= {})[:quality] = _1 }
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

    def banks(args)
      told = {}
      OptionParser.new { |all| all.on('--env FILE') { told[:env] = _1 } }.parse!(args)
      prepare!(told)
      PhotoFinder.states.each do |state|
        needs = state[:needs].empty? ? 'needs no key' : "needs #{state[:needs].join(' and ')}"
        @out.puts("#{state[:key].to_s.ljust(12)} #{state[:state].ljust(8)} #{needs}")
      end
      0
    end

    # One line, once a week: the search does without the keys that are not there.
    def attention!
      banks = Guard.banks
      return if banks.empty? || Guard.spoken?

      @err.puts("no key for #{banks.map(&:title).join(', ')}: photo_finder keys opens a page to give them, or to do without")
    end

    # The page of keys, in the browser of this computer, till Ctrl+C.
    def keys(args)
      told = { env: '.env', port: 0, open: true }
      parser = OptionParser.new do |all|
        all.banner = 'photo_finder keys [options]'
        all.on('--env FILE', 'where the keys are kept, NAME=value (.env)') { told[:env] = _1 }
        all.on('--port NUMBER', Integer, 'of the page (any that is free)') { told[:port] = _1 }
        all.on('--locale LANGUAGE', Texts.locales, Texts.locales.join(' | ')) { PhotoFinder.config.locale = _1 }
        all.on('--no-open', 'do not open the browser') { told[:open] = false }
        all.on('-h', '--help') { told[:help] = true }
      end
      parser.parse!(args)
      return say(parser.help) if told[:help]

      prepare!(told, fresh: true)
      serve(told)
    end

    def serve(told)
      require_relative 'server'
      server = Server.new(port: told[:port])
      # the address lets in whoever opens it first, and once
      @out.puts("the keys go to #{told[:env]}, Ctrl+C when done", server.address)
      browse(server.address) if told[:open]
      server.run
      0
    rescue Interrupt
      server&.stop
      0
    end

    def browse(address)
      command = RbConfig::CONFIG['host_os'].include?('darwin') ? 'open' : 'xdg-open'
      Process.detach(spawn(command, address, out: File::NULL, err: File::NULL))
    rescue SystemCallError
      nil # there is no browser here: the address is printed
    end

    # Only its own files, by their form.
    def clean
      say("thrown away: #{Store::Files.new(self.class.folder).clean!(older_than: 24 * 60 * 60)}")
    end

    # What the sight needs, all in one go: the gems, into the bundle when there is one, and the model.
    def sight
      require_relative 'sight'
      if ENV.key?('BUNDLE_GEMFILE') && Sight::GEMS.keys.any? { !Gem.loaded_specs.key?(_1) }
        added = Sight::GEMS.all? { |name, version| system('bundle', 'add', name, '--version', "~> #{version}") }
        return wrong('the gems were not added to the bundle') unless added

        # this process began without them
        return system('bundle', 'exec', 'photo_finder', 'sight') ? 0 : 1
      end
      eyes = Sight.prepare!
      near = Sight.near(eyes.words('a red apple'), eyes.words('an apple'))
      far = Sight.near(eyes.words('a red apple'), eyes.words('a railway station at night'))
      raise Error, 'the model does not tell one thing from another' unless near > far

      say("the sight is ready: #{Sight.folder}")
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
        all.on('--country NAME', 'photos whose source names it first, none of another country') { told[:words]['country'] = _1 }
        all.on('--must-show WHOM', Task::MUST_SHOW, 'person: somebody must be on it') { told[:words]['must_show'] = _1 }
        all.on('--shape SHAPE', Task::SHAPES.keys, Task::SHAPES.keys.join(' | ')) { told[:words]['shape'] = _1 }
        all.on('--min-width PIXELS', Integer) { told[:words]['min_width'] = _1 }
        all.on('--without BANKS', Array, 'banks not to be asked: openverse,nasa') { told[:without] = _1 }
        all.on('--credit', 'let in photos whose author must be named') { told[:words]['credit'] = true }
        all.on('--out FOLDER', 'where the photos go (photos)') { told[:out] = _1 }
        all.on('--env FILE', 'a file with the keys, NAME=value') { told[:env] = _1 }
        all.on('--exclude WORDS', Array, 'words no photo may have in its title or tags') { told[:exclude] = _1 }
        all.on('--threads NUMBER', Integer, 'tasks at once (4)') { told[:threads] = _1 }
        all.on('--wait SECONDS', Integer, 'how long to wait for the limits of the banks (180)') { told[:wait] = _1 }
        all.on('--count NUMBER', Integer, 'so many different photos of one task') { told[:count] = _1 }
        all.on('--used FILE', 'a list of the photos used: none like them comes, the new ones are added') { told[:used] = _1 }
        all.on('--webp', 'a WebP beside each raw file too') { told[:convert] ||= {} }
        sizes(all, told)
        all.on('--sight', 'look at the pictures too; needs photo_finder sight once') { told[:sight] = true }
        all.on('--again', 'look again for what got a gradient before') { told[:again] = true }
        all.on('--verbose', 'tell what each bank answered') { told[:verbose] = true }
        all.on('-h', '--help') { told[:help] = true }
      end
    end

    # fresh: the file of the keys may not be there yet
    def prepare!(told, fresh: false)
      raise Error, "no file #{told[:env]}" unless told[:env].nil? || fresh || File.file?(told[:env])

      config = PhotoFinder.config
      config.folder ||= self.class.folder
      config.key_store = KeyStore::EnvFile.new(told[:env]) if told[:env]
      config.banks = without(told[:without], config.banks) if told[:without]
      look! if told[:sight]
      config.exclude += told[:exclude] if told[:exclude]
      config.logger.level = Logger::INFO if told[:verbose]
    end

    # The command waits for it: there is nothing else to do meanwhile.
    def look!
      require_relative 'sight'
      Sight.prepare!
      PhotoFinder.config.sight = true
    end

    def without(names, banks)
      unknown = names - Banks.all.map { _1.key.to_s }
      raise TaskError, "no bank #{unknown.join(', ')}: #{Banks.all.map(&:key).join(', ')}" if unknown.any?

      banks - names.map(&:to_sym)
    end

    def find_all(folder, told)
      lock = Mutex.new
      began = PhotoFinder.now
      done = Batch.new(folder, out: told[:out], threads: told[:threads], again: told[:again], patience: told[:wait],
                               used: used(told), convert: told[:convert]) do |one|
        lock.synchronize { tell(one) }
      end.call
      failed = done.count(&:error)
      gradients = done.count { _1.result&.placeholder? }
      @out.puts("photos: #{done.size - failed - gradients}, gradients: #{gradients}, failed: #{failed}, " \
                "seconds: #{(PhotoFinder.now - began).round}")
      asked = Banks.requests
      @out.puts("requests: #{asked.values.sum} (#{asked.map { |key, count| "#{key} #{count}" }.join(', ')})") if asked.any?
      failed.zero? ? 0 : 1
    end

    def tell(one)
      return waits(one.ident, one.wait) if one.wait

      one.error ? @err.puts("#{one.ident}: #{one.error}") : line(one.ident, one.path, one.result)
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
