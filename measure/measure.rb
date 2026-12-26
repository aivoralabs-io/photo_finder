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
  config.models = ENV['MODELS'] if ENV['MODELS']
end
PhotoFinder.banks.each do |bank|
  # the limits are kept as with a real bank, so the load is spread in the same way
  bank.define_singleton_method(:found) do |words, task|
    take_turn!
    rows = answers.fetch(key, {}).fetch("#{words}|#{task.shape}", [])
    rows.map do |row|
      # recorded before the words of the address were taken too
      about = key == :pixabay ? [row['about'], bank.send(:slug, row['page'])].join(', ') : row['about']
      PhotoFinder::Photo.of(row.merge('url' => row['page'], 'about' => about, 'thumb' => SMALLER[row['page']]))
    end
  end
end

# The small copies are fetched once; the file itself is only said to be of the size the bank told.
SMALL = File.join(folder, 'small')
FileUtils.mkdir_p(SMALL)
KEPT = ->(url) { File.join(SMALL, Digest::SHA256.hexdigest(url.to_s)) }
# the address of one copy differs from answer to answer: one that is there already is taken
SMALLER = answers.values.flat_map(&:values).flatten.group_by { _1['page'] }.transform_values do |rows|
  copies = rows.map { _1['thumb'] }
  copies.find { File.exist?(KEPT.call(_1)) } || copies.first
end
SIZES = answers.values.flat_map(&:values).flatten.to_h { |row| [row['page'], row.values_at('width', 'height')] }
PhotoFinder::Finder::Hosts.prepend(Module.new do
  def download(url, **)
    return head(*SIZES[url]) if SIZES.key?(url)

    path = KEPT.call(url)
    raise PhotoFinder::Error, 'no copy kept' if ENV['OFFLINE'] && !File.exist?(path)

    File.binwrite(path, super) unless File.exist?(path)
    File.binread(path)
  end

  def head(width, height)
    "\xFF\xD8\xFF\xC0".b + [11, 8, height, width, 1, 1, 0x11,
                            0].pack('nCnnC4') + "\xFF\xDA".b + [8, 1, 1, 0, 0, 63, 0].pack('nC6') +
      "\xFF\xD9".b
  end
end)

LOOKS = [0, 0] # rubocop:disable Style/MutableConstant
if ENV['PHOTO_FINDER_SIGHT'] == '1'
  require 'photo_finder/sight'
  # what the model said of each picture and words is kept in this file, so that a run costs little; the looks are counted
  kept = ENV['SEEN'] && File.exist?(ENV['SEEN']) ? Marshal.load(File.binread(ENV['SEEN'])) : {} # rubocop:disable Security/MarshalLoad
  at_exit { File.binwrite(ENV['SEEN'], Marshal.dump(kept)) if ENV['SEEN'] }
  PhotoFinder::Sight.prepend(Module.new do
    define_method(:picture) do |bytes|
      LOOKS[0] += 1
      kept[Digest::SHA256.digest(bytes)] ||= super(bytes)
    end
    define_method(:words) do |text|
      (@asked ||= {})[text] = true
      LOOKS[1] = @asked.size
      kept[text.downcase] ||= super(text)
    end
  end)
end

name = File.basename(tasks_path, '.yml')
out = File.join(__dir__, 'out')
FileUtils.mkdir_p(out)
before = File.exist?(File.join(out, "#{name}.json")) ? JSON.parse(File.read(File.join(out, "#{name}.json"))) : {}
used = PhotoFinder::Used.new
sure = {}
doubt = {}
counts = Hash.new(0)
began = PhotoFinder.now
worked = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
rows = YAML.load_file(tasks_path).map do |ident, told|
  result = PhotoFinder.find(told.merge('ident' => ident), used: used, patience: 3600)
  sure[ident] = result.about['sure']
  doubt[ident] = result.about['doubt']
  result.about.fetch('counts', {}).each { |why, count| counts[why] += count }
  photos = result.placeholder? ? [] : [result.about.merge('thumb' => nil), *result.spares].map { PhotoFinder::Photo.of(_1) }
  photos.first&.thumb = SMALLER[photos.first.page]
  [ident, PhotoFinder::Task.new(told.merge('ident' => ident)), photos,
   photos.empty? ? 'gradient' : verdicts.dig(ident, photos.first.page) || 'unseen']
end
seconds = (PhotoFinder.now - began).round
puts("seconds: #{seconds}, of the processor: #{(Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) - worked).round}, " \
     "looked at: #{LOOKS[0]}, words: #{LOOKS[1]}")

rows.each do |ident, _, photos, verdict|
  first = photos.first
  verdict += "? #{doubt[ident]}" if sure[ident] == false && PhotoFinder.config.eyes
  changed = before.key?(ident) && before[ident] != first&.page ? '*' : ' '
  puts("#{changed} #{verdict.ljust(8)} #{ident.ljust(22)} #{first ? "#{first.score} #{first.bank} #{first.page}" : '-'}")
end
requests = PhotoFinder::Banks.requests
puts("requests: #{requests.values.sum}, #{(requests.values.sum / rows.size.to_f).round(2)} a photo (#{requests.inspect})")
puts(counts.map { |why, count| "#{why}: #{count}" }.join(', '))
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
