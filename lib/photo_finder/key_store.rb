# frozen_string_literal: true

require 'fileutils'

module PhotoFinder
  # Where the keys a person gives are kept. An application gives a store of its own (config.key_store) with read(name),
  # write(name, value) and delete(name); it may also have ignored?(key), ignore!(key) and unignore!(key) for the banks a
  # person decided to do without — else their list is written beside the keys, under IGNORED.
  module KeyStore
    IGNORED = 'PHOTO_FINDER_IGNORED'

    # A file of lines NAME=value. Only the line of the name given is touched; the file is for its owner only.
    class EnvFile
      LINE = /\A\s*(?:export\s+)?([A-Za-z_]\w*)\s*=\s*(.*?)\s*\z/
      NAME = /\A[A-Za-z_]\w*\z/
      VALUE = %r{\A[A-Za-z0-9._~+/=:@,-]+\z}
      LOCK = Mutex.new

      def initialize(path)
        @path = File.expand_path(path)
      end

      def read(name)
        value = lines.filter_map { pair(_1) }.reverse.find { _1.first == name }&.last or return
        value.match?(/\A(["']).*\1\z/) ? value[1..-2] : value.sub(/\s+#.*\z/, '')
      end

      def write(name, value)
        raise Error, 'not a name of a key' unless name.match?(NAME)
        raise Error, 'the value has signs that no key has' unless value.match?(VALUE)

        change { |kept| put(kept, name, "#{name}=#{value}") }
      end

      def delete(name) = change { |kept| kept.reject { pair(_1)&.first == name } }

      private

      def lines(path = @path)
        File.file?(path) ? File.readlines(path, chomp: true, encoding: 'UTF-8') : []
      end

      def pair(line) = line.scrub.match(LINE)&.captures

      # In the place of the last line of the name, or at the end.
      def put(kept, name, line)
        at = kept.rindex { pair(_1)&.first == name }
        at ? kept[at] = line : kept << line
        kept
      end

      # Whoever reads the file meets the old one or the new one; a link stays a link.
      def change
        LOCK.synchronize do
          target = File.exist?(@path) ? File.realpath(@path) : @path
          part = "#{target}.#{Process.pid}.part"
          FileUtils.rm_f(part)
          File.open(part, File::WRONLY | File::CREAT | File::EXCL, 0o600) { |file| file.puts(yield(lines(target))) }
          File.rename(part, target)
        end
        true
      end
    end
  end
end
