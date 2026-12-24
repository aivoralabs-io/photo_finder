# frozen_string_literal: true

# How good the judging is: the tasks, the answers kept by measure/record.rb, and what a person said of the photos chosen.
#
#   ruby -Ilib measure/measure.rb <file of tasks> <folder of answers> [file of verdicts]
#
# For each task it prints the photo chosen now, its verdict (right | wrong | unseen) and whether the choice differs from that
# of the run before (measure/out/<tasks>.json), then the totals; measure/out/<tasks>.html is a sheet of the thumbnails, each
# with the next ones.
# The verdicts: { ident => { page => 'right' | 'wrong' } }.
require 'photo_finder'
require 'zlib'

tasks_path, folder, verdicts_path = ARGV
verdicts = verdicts_path && File.exist?(verdicts_path) ? YAML.load_file(verdicts_path) : {}
answers = Dir[File.join(folder, '*.json.gz')].to_h do |path|
  [File.basename(path, '.json.gz').to_sym, JSON.parse(Zlib.gunzip(File.binread(path)))]
end

PhotoFinder.configure do |config|
  config.logger = nil
  config.banks &= answers.keys
  config.keys = PhotoFinder::Banks.names.to_h { [_1, 'recorded'] }
end
PhotoFinder.banks.each do |bank|
  # the limits are kept as with a real bank, so the load is spread in the same way
  bank.define_singleton_method(:found) do |words, task|
    take_turn!
    rows = answers.fetch(key, {}).fetch("#{words}|#{task.shape}", [])
    rows.map do |row|
      # recorded before the words of the address were taken too
      about = key == :pixabay ? [row['about'], bank.send(:slug, row['page'])].join(', ') : row['about']
      PhotoFinder::Photo.of(row.merge('url' => row['page'], 'about' => about))
    end
  end
end

name = File.basename(tasks_path, '.yml')
out = File.join(__dir__, 'out')
FileUtils.mkdir_p(out)
before = File.exist?(File.join(out, "#{name}.json")) ? JSON.parse(File.read(File.join(out, "#{name}.json"))) : {}
taken = PhotoFinder::Taken.new
rows = YAML.load_file(tasks_path).map do |ident, told|
  task = PhotoFinder::Task.new(told.merge('ident' => ident))
  begin
    photos = PhotoFinder::Finder.new(task, taken: taken).candidates(6)
  rescue PhotoFinder::Busy => e
    sleep(e.wait || raise)
    retry
  end
  taken.take!(photos.first.name) if photos.any?
  verdict = photos.empty? ? 'gradient' : verdicts.dig(ident, photos.first.page) || 'unseen'
  [ident, task, photos, verdict]
end

rows.each do |ident, _, photos, verdict|
  first = photos.first
  changed = before.key?(ident) && before[ident] != first&.page ? '*' : ' '
  puts("#{changed} #{verdict.ljust(8)} #{ident.ljust(22)} #{first ? "#{first.score} #{first.bank} #{first.page}" : '-'}")
end
requests = PhotoFinder::Banks.requests
puts("requests: #{requests.values.sum}, #{(requests.values.sum / rows.size.to_f).round(2)} a photo (#{requests.inspect})")
puts(rows.map(&:last).tally.sort.map { |verdict, count| "#{verdict}: #{count}" }.join(', '))
File.write(File.join(out, "#{name}.json"), JSON.pretty_generate(rows.to_h { |ident, _, photos, _| [ident, photos.first&.page] }))
File.write(File.join(out, "#{name}-photos.json"), JSON.generate(rows.to_h do |ident, _, photos, said|
  [ident, [said, photos.map(&:row)]]
end))

cells = rows.map do |ident, task, photos, verdict|
  shown = photos.map do |photo|
    about = CGI.escapeHTML(photo.about.to_s)
    %(<a href="#{CGI.escapeHTML(photo.page)}" title="#{about}"><img src="#{CGI.escapeHTML(photo.thumb.to_s)}" alt=""></a>)
  end
  "<section><h2>#{ident}: #{verdict}</h2><p>#{CGI.escapeHTML(task.phrases.join('; '))}</p>#{shown.join}</section>"
end
style = 'body{font:14px sans-serif}img{height:150px;margin:2px}h2{font-size:15px;margin:16px 0 0}p{margin:0 0 4px}'
File.write(File.join(out, "#{name}.html"), "<!doctype html><meta charset=utf-8><style>#{style}</style>#{cells.join}")
