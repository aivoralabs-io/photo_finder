# frozen_string_literal: true

module PhotoFinder
  # The keys in a file of lines NAME=value. Only the names asked for are looked at; nothing of it is ever told.
  module EnvFile
    module_function

    def read(path, names)
      File.readlines(path, chomp: true, encoding: 'UTF-8').each_with_object({}) do |line, found|
        name, value = line.scrub.match(/\A\s*(?:export\s+)?([A-Za-z_]\w*)\s*=\s*(.*?)\s*\z/)&.captures
        next unless names.include?(name)

        found[name] = value.match?(/\A(["']).*\1\z/) ? value[1..-2] : value.sub(/\s+#.*\z/, '')
      end
    end
  end
end
