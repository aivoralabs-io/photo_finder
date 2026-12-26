# frozen_string_literal: true

# Asks the banks once for all the tasks and keeps what they said, so that a change of the judging is measured without them:
#
#   ruby -Ilib measure/record.rb <file with the keys> <file of tasks> <folder> [bank bank …]
#
# Each bank gets a file of its own in the folder. A bank without its key is left out.
# No key and no address of a file is kept: only what the judging sees.
require 'photo_finder/cli'
require 'zlib'

keys, tasks, target, *only = ARGV
PhotoFinder.configure do |config|
  config.key_store = PhotoFinder::KeyStore::EnvFile.new(keys)
  config.logger = nil
  config.banks -= [:phylopic]
end
tasks = YAML.load_file(tasks).map { |ident, told| PhotoFinder::Task.new(told.merge('ident' => ident)) }

# { bank => [[words, task], …] }
asked = Hash.new { |all, bank| all[bank] = [] }
tasks.each do |task|
  phrases = task.phrases
  phrases = phrases.map { "#{_1} #{task.country}" } + phrases if task.country
  phrases.each { |words| PhotoFinder::Banks.groups(words, kind: task.kind).flatten.each { |bank| asked[bank] << [words, task] } }
end

def ask(bank, words, task, tries = 4)
  Thread.current[:photo_finder_till] = PhotoFinder.now + 120
  bank.photos(words, task).map { |photo| photo.row.except('url') }
rescue PhotoFinder::Busy => e
  return warn("#{words}: #{e.message}") if (tries -= 1).zero?

  sleep(15)
  PhotoFinder::Rests.forget!(bank.key)
  retry
rescue PhotoFinder::Error => e
  warn("#{words}: #{e.message}")
end

FileUtils.mkdir_p(target)
asked.select { |bank, _| only.empty? || only.include?(bank.key.to_s) }.map do |bank, list|
  Thread.new do
    answers = list.uniq.to_h { |words, task| ["#{words}|#{task.shape}", ask(bank, words, task)] }.compact
    Zlib::GzipWriter.open(File.join(target, "#{bank.key}.json.gz")) { |file| file.write(JSON.generate(answers)) }
    puts("#{bank.key}: #{answers.size} answers of #{list.uniq.size}, #{answers.values.sum(&:size)} photos")
  end
end.each(&:join)
