# frozen_string_literal: true

require 'fileutils'

module PhotoFinder
  # What was found: the bytes as the bank gave them, their extension, and what is told of them (about): bank, page, author,
  # licence, credit, width, height, bytes, score, words, task, spares; of a gradient — placeholder: true, reason, and later: true
  # when a bank was down or off and it is worth asking again; wait: in so many seconds, when only a limit was in the way.
  # When it was asked to be converted, body is the picture made, and raw — the file of the bank: raw.body, raw.extension.
  Raw = Struct.new(:body, :extension)
  Result = Struct.new(:ident, :body, :extension, :about, :raw, keyword_init: true) do
    # What a search before wrote: the path of the picture or of the <ident>.yml beside it. => [about, the folder]
    def self.about(path)
      path = File.expand_path(path)
      file = path.end_with?('.yml') ? path : "#{path.delete_suffix(File.extname(path))}.yml"
      about = YAML.safe_load_file(file)
      raise Error, "#{file}: not written by this gem" unless about.is_a?(Hash) && about['task'].is_a?(Hash)

      [about, file.delete_suffix("/#{about['task']['ident']}.yml")]
    rescue SystemCallError, Psych::Exception => e
      raise Error, "#{file}: #{e.class}"
    end

    def placeholder? = about['placeholder'] == true
    def later? = about['later'] == true
    def wait = about['wait']
    def spares = Array(about['spares'])

    # <folder>/<ident>.<extension>, the raw file, when there is one, and <ident>.yml beside them, which is written last. The path
    # of the picture.
    def write(folder)
      base = File.join(File.expand_path(folder), ident)
      FileUtils.mkdir_p(File.dirname(base))
      before = known("#{base}.yml")
      path = "#{base}.#{extension}"
      first = "#{base}#{'.raw' if raw.extension == extension}.#{raw.extension}" if raw
      Result.whole(first, raw.body) if raw
      Result.whole(path, body)
      files = { 'file' => path, 'raw' => first }.compact.transform_values { File.basename(_1) }
      Result.whole("#{base}.yml", YAML.dump(files.merge(about)))
      (before - files.values).each { FileUtils.rm_f(File.join(File.dirname(base), _1)) }
      path
    end

    # Whoever reads the file meets the old one or the new one, never a part.
    def self.whole(path, bytes)
      part = "#{path}.#{Process.pid}-#{Thread.current.object_id}.part"
      File.binwrite(part, bytes)
      File.rename(part, path)
    ensure
      FileUtils.rm_f(part)
    end

    private

    # The names of the files of a search before; a task lying there is not to be written over.
    def known(path)
      return [] unless File.file?(path)

      told = YAML.safe_load_file(path)
      raise Error, "#{path} is not ours: give another folder for the photos" unless told.is_a?(Hash) && told['file']

      told.values_at('file', 'raw').compact.grep(/\A#{Regexp.escape(File.basename(ident))}(\.raw)?\.\w+\z/)
    rescue Psych::Exception
      raise Error, "#{path} is not ours: give another folder for the photos"
    end
  end
end
