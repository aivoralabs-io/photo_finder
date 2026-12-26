# frozen_string_literal: true

module PhotoFinder
  class Sources
    # A source among the banks. Whatever it does, the search goes on: it is waited for so long and no longer, its fault is a line
    # in the log, and then it rests for a few minutes.
    class Entry < Bank
      # It failed or is silent. Nobody is told to come later for it: the search goes on without it.
      class Failed < Error; end
      class Late < StandardError; end

      about title: 'a source', credit: :by_licence, limits: []

      WITHIN = 5
      # the most photos of one answer that are looked through
      MOST = 100
      BANNED_FOR = 600
      NOT_GIVEN = 'the source does not give it'

      attr_reader :key, :source, :title, :good_for, :limits, :keep, :seconds
      attr_accessor :on

      def initialize(key, source, title: nil, checked: false, within: WITHIN, keep: 0, limits: [], good_for: %i[common])
        @key = key
        @source = source
        @title = title || key.to_s
        @checked = checked
        @seconds = within
        @keep = keep
        @limits = limits
        @good_for = good_for
        @on = true
        @lock = Mutex.new
        super()
      end

      # A little more than it is given: it is stopped here first.
      def within = seconds + 1

      def off
        return 'off' unless on

        rest = Rests.rest(key)
        return "resting until #{till(rest)}, #{rest['why']}" if rest

        'not ready' unless ready?
      end

      def state = { key: key, title: title, state: off || 'on', needs: [], missing: [], last: Rests.last(key) }

      def photos(words, task, country = nil)
        known(words, task, country) || begin
          take_turn!
          list = noted { guarded(:search) { spread(measured(made(source.search(ask(words, task, country))))) } }
          Rests.keep(kept_as([words, country], task), list.map(&:row), keep) if keep.positive?
          list
        end
      rescue Busy => e # over its own limits: nobody waits for that
        raise Failed, e.message
      end

      def known(words, task, country = nil)
        Rests.kept(kept_as([words, country], task))&.map { Photo.of(_1) } if keep.positive?
      end

      # The bytes; nil — it has none of its own.
      def file(photo) = bytes(:file, photo, PhotoFinder.config.download_timeout)
      def small(photo) = bytes(:small, photo, seconds)

      # Error — it may not be taken; when the source cannot say, it is not.
      def take!(photo, task)
        raise Error, NOT_GIVEN if own?(:taken) && Rests.rest(key)

        answer = guarded(:taken) { source.taken(photo.dup, task) } if own?(:taken)
        raise Error, NOT_GIVEN if answer == false
      rescue Failed
        raise Error, NOT_GIVEN
      end

      def released(photo, task) = tell(:released, photo.dup, task)
      def refused(photo, task, reason) = tell(:refused, photo.dup, task, reason)

      # Rows with page, look…; asked once in a while, and while it does not answer the last list holds.
      def banned
        return [] unless own?(:banned)

        @lock.synchronize do
          next @banned if @banned && PhotoFinder.now < @asked_again

          @asked_again = PhotoFinder.now + BANNED_FOR
          @banned = begin
            guarded(:banned, rest: false) { rows(source.banned) }
          rescue Failed
            @banned || []
          end
        end
      end

      def ask(words, task, country = nil)
        Source::Ask.new(words: words, phrases: task.phrases, shape: task.shape, min_width: task.min_width,
                        min_height: task.min_height, country: country, person: task.person, count: MOST,
                        credit: task.credit?, seconds: seconds, task: task)
      end

      def made(list)
        raise Error, 'it gave no list' unless list.nil? || list.is_a?(Array)

        free = own?(:licences) ? Array(source.licences).map { _1.to_s.downcase } : []
        list.to_a.first(MOST).filter_map { one(_1, free) }
      end

      private

      def ready?
        !own?(:ready?) || guarded(:ready?) { source.ready? }
      rescue Failed
        false
      end

      # An answer is kept for the like tasks only.
      def kept_as(words, task) = [super, task.person, task.phrases].to_json

      def own?(name) = source.respond_to?(name)

      # One that cannot be read is left, the others stay.
      def one(row, free)
        row = row.to_h.transform_keys(&:to_s)
        licence = row['licence'].to_s.downcase
        said = row.slice('id', 'url', 'thumb', 'path', 'width', 'height', 'page', 'year', 'place', 'country', 'person')
        made = photo(licence: licence, author: row['author'], credit: row['credit'], **said.transform_keys(&:to_sym),
                     about: text(row['about'], row['tags']), look: print_of(row['look']), free: free.include?(licence))
        made.source = key.to_s
        made.bank = row['bank'].to_s unless row['bank'].to_s.empty?
        made.country_by = Array(row['country_by']).map(&:to_s)
        made.checked = row['checked'].nil? ? @checked : row['checked']
        made
      rescue NoMethodError, TypeError, ArgumentError => e
        PhotoFinder.log(:warn, "#{key}: a photo is not understood (#{e.class})")
        nil
      end

      def print_of(look) = look.is_a?(String) ? Integer(look, 16) : look

      def rows(list)
        Array(list).map do |row|
          row = row.is_a?(String) ? { 'page' => row } : row.to_h.transform_keys(&:to_s)
          row.merge('look' => print_of(row['look']))
        end
      end

      def size(photo)
        head = photo.path ? File.binread(photo.path, HEAD) : file(photo)
        return super if head.nil?

        picture = Picture.read(head)
        [picture.width, picture.height] if picture
      rescue Error, SystemCallError
        nil
      end

      def bytes(name, photo, seconds)
        return unless own?(name)
        raise Error, "#{key}: it rests" if Rests.rest(key) # silent once, it would be so for each photo

        given = guarded(name, seconds, rest: false) { source.public_send(name, photo.dup) }
        return if given.nil?
        raise Error, "#{key}: #{name} gave no bytes" unless given.is_a?(String)
        raise Error, "#{key}: the file is too large" if given.bytesize > PhotoFinder.config.max_bytes

        given.b
      end

      # What it is only told of: its fault changes nothing, and it is not told for a while.
      def tell(name, *told)
        return if !own?(name) || (@deaf && PhotoFinder.now < @deaf)

        guarded(name, rest: false) { source.public_send(name, *told) }
        nil
      rescue Failed
        @deaf = PhotoFinder.now + Rests::BUSY
        nil
      end

      # rest: whether after a fault it is left alone for a few minutes; one that is silent is, always.
      def guarded(name, limit = seconds, rest: true, &block)
        thread = Thread.new do
          Thread.current.report_on_exception = false
          Banks.wrapped(&block)
        end
        raise Late, "no answer in #{limit} s" unless thread.join(limit)

        thread.value
      rescue Failed
        raise
      rescue StandardError, ScriptError, SystemStackError => e
        why = "#{name}: #{fault(name, e)}"
        PhotoFinder.log(:warn, "#{key}: #{why}")
        Rests.rest!(key, Rests::BUSY, why) if rest || e.is_a?(Late)
        raise Failed, "#{key}: #{why}"
      end

      # The text of a foreign error may hold a key or an address: only its class is told, and the line of the source.
      def fault(name, error)
        return error.message if error.is_a?(Error) || error.is_a?(Late)

        place = source.is_a?(Source::Block) ? source.block : (source.method(name) if own?(name))
        path = place.source_location&.first if place.respond_to?(:source_location)
        lines = error.backtrace_locations.to_a
        line = lines.find { _1.path == path } || lines.first
        [error.class, ("at #{File.basename(line.path)}:#{line.lineno}" if line)].compact.join(' ')
      end
    end
  end
end
