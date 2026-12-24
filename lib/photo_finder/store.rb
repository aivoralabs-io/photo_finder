# frozen_string_literal: true

require 'fileutils'

module PhotoFinder
  # Where the answers of the banks and their rests are kept. The two here serve one process and one computer; an application of
  # many processes gives its cache (Rails.cache has the same methods).
  module Store
    class Memory
      ROOM = 5000

      def initialize
        @rows = {}
        @lock = Mutex.new
      end

      def read(key) = @lock.synchronize { alive(key) }

      def write(key, value, expires_in: nil)
        @lock.synchronize { put(key, value, expires_in) }
        true
      end

      def increment(key, by = 1, expires_in: nil)
        @lock.synchronize do
          known = alive(key)
          known ? @rows[key][0] = known + by : put(key, by, expires_in)
          @rows[key].first
        end
      end

      def delete(key) = @lock.synchronize { !@rows.delete(key).nil? }

      private

      def alive(key)
        value, till = @rows[key]
        return value if till.nil? || till > Time.now

        @rows.delete(key)
        nil
      end

      def put(key, value, expires_in)
        @rows.delete(@rows.first.first) if @rows.size >= ROOM
        @rows[key] = [value, expires_in && (Time.now + expires_in)]
      end
    end

    # One small file for a key; the processes of one computer wait for each other.
    class Files
      NAME = /\A\h{64}\.json\z/

      attr_reader :folder

      def initialize(folder)
        @folder = File.join(File.expand_path(folder), 'answers')
      end

      def read(key)
        File.open(path(key), 'r') { |file| locked(file, File::LOCK_SH) { alive(file) } }
      rescue Errno::ENOENT
        nil
      end

      def write(key, value, expires_in: nil)
        change(key) { [value, till(expires_in)] }
        true
      end

      def increment(key, by = 1, expires_in: nil)
        change(key) { |known, ends| known ? [known + by, ends] : [by, till(expires_in)] }
      end

      def delete(key)
        FileUtils.rm_f(path(key))
        true
      end

      # Removes its own files that were not touched for so many seconds; how many.
      def clean!(older_than: 0)
        return 0 unless File.directory?(folder)

        old = Dir.children(folder).grep(NAME).map { File.join(folder, _1) }.select { File.mtime(_1) <= Time.now - older_than }
        old.each { FileUtils.rm_f(_1) }.size
      end

      private

      def path(key) = File.join(folder, "#{Digest::SHA256.hexdigest(key.to_s)}.json")

      def till(expires_in) = expires_in && (Time.now.to_f + expires_in)

      def alive(file)
        value, ends = row(file)
        value if ends.nil? || ends > Time.now.to_f
      end

      def row(file)
        file.rewind
        JSON.parse(file.read)
      rescue JSON::ParserError
        []
      end

      def change(key)
        FileUtils.mkdir_p(folder, mode: 0o700)
        File.open(path(key), File::RDWR | File::CREAT, 0o600) do |file|
          locked(file, File::LOCK_EX) do
            value, ends = yield(alive(file), row(file)[1])
            file.rewind
            file.truncate(0)
            file.write(JSON.generate([value, ends]))
            file.flush
            value
          end
        end
      end

      def locked(file, how)
        file.flock(how)
        yield
      ensure
        file.flock(File::LOCK_UN)
      end
    end
  end
end
