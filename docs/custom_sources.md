# Sources of your own

photo_finder asks its banks for photos. You can add places of your own: the library of your application, a folder, a bank the gem
does not know. A source is one class with one method; the gem does the rest as for its banks: judges the words, looks at the
pictures, keeps the size, the licence and the country, takes no photo twice and writes down where it is from.

- [The smallest one](#the-smallest-one)
- [What search is given, and what it gives](#what-search-is-given-and-what-it-gives)
- [Registration and priority](#registration-and-priority)
- [Photos checked by a person](#photos-checked-by-a-person)
- [Files and hooks](#files-and-hooks)
- [When it fails](#when-it-fails)
- [Example: a folder](#example-a-folder)
- [Example: an HTTP API with a key](#example-an-http-api-with-a-key)
- [Testing](#testing)
- [A gem of its own](#a-gem-of-its-own)

## The smallest one

```ruby
PhotoFinder.config.sources.register(:shelf, priority: 10) do |ask|
  [{ path: '/srv/photos/cup.jpg', about: 'cup of coffee', licence: 'cc0' }]
end
```

Anything with `search(ask)` will do: an object, its class, or a block as here. `PhotoFinder::Source` is there to inherit from: it
has all the other methods, each doing nothing.

## What search is given, and what it gives

`ask` tells what is wanted now:

| field | |
|---|---|
| `words` | what to look for, in English: *cup of coffee* |
| `phrases` | all that the task has, the thing first, then its neighbours; `search` is called for each in its turn |
| `shape` | `wide`, `tall`, `square`, `any` |
| `min_width`, `min_height` | in pixels |
| `country` | only photos of this country are wanted now, as `ukraine`; after that you are asked again with `nil`, any country |
| `person` | `true`: somebody must be on it; `false`: nobody may; `nil`: it is all the same |
| `count` | more photos than this are not looked through |
| `credit` | whether a photo that asks for a credit will do |
| `seconds` | how long you are waited for |
| `task` | the whole task, with `task.ident` |

These save you work, they are not a duty: whatever you give is checked again.

The answer is an Array, the best first, of Hash with

| field | |
|---|---|
| `licence` | **needed**: `cc0`, `pdm`, `cc-by 4.0`, `cc-by-sa 4.0` or a name of yours, see `licences` below |
| `about`, `tags` | **one of them is needed**: what is on the photo, in English. The photo is chosen by these words |
| `url`, `path` | where the picture is: an https address open to all, or a file here. Neither is needed when `file(photo)` gives it. Never pass on a `path` that came from the network |
| `id` | yours; it comes back with the photo to all your methods, and stands in `about['id']` |
| `page` | the page of the photo; it is known by it, or else by `url`, `path` or `id` |
| `width`, `height` | of the whole picture; without them the file is read to find out, for the first few photos only |
| `thumb` | the address of a small copy, some 300 to 600 pixels |
| `author`, `credit`, `year` | |
| `bank` | where the photo is from at first; `about['bank']` says it, and `about['source']` the name of your source |
| `country`, `country_by` | where it was taken, and the words that say so: `'ukraine'`, `['lviv']` |
| `place` | the same in words: *Lviv, Ukraine* |
| `person` | whether somebody is on it |
| `look` | the print the gem has given for it before, `about['look']`: photos that look alike are told by it |
| `checked` | whether a person has looked at it |

A photo with a field that cannot be read is left out with a line in the log, the others stay.

## Registration and priority

```ruby
PhotoFinder.configure do |config|
  config.sources.register(:my_library, MyLibrary.new, priority: 10, checked: true)
  config.sources.register(:stock, StockApi.new, priority: 5, within: 8, limits: [[100, 3600]], keep: 3600)

  config.sources.prioritize(:wikimedia, 3)   # a bank before the others
  config.sources.prioritize(:nasa, -5)       # and one after all of them
  config.sources.off(:openverse)             # not asked; on(:openverse) brings it back
end
```

**The higher the priority, the sooner it is asked. The banks have 0**, so a source of 1 and more comes before them and one below
0 only when they have nothing. Those of one priority are a tier. The next tier is asked only when the one before has too few good
photos for the words:

- `config.sources.enough = 1` — how many good photos are gathered before one is chosen. More gives a wider choice for more requests.
- `config.sources.together = true` — all are asked at once, and the best photo of all is taken. It costs a request to each of them
  for every search, and takes as long as the slowest.

`config.library`, where you have it, is still tried before any source.

| option | |
|---|---|
| `priority` | 0 |
| `checked` | `false`; `true`: a person has looked at each photo of it |
| `within` | 5, the seconds it is waited for |
| `limits` | none; `[[requests, seconds], …]`: over them it is passed by |
| `keep` | 0, the seconds an answer is kept for the same question. Only for a source whose answer does not depend on `ask.task` |
| `good_for` | `[:common]`; also `:art`, `:history`, `:nature`, `:space`… as of the banks: without `:common` it is asked of these only |
| `title` | its name for a person, in `PhotoFinder.states` |

## Photos checked by a person

`checked: true`, of the source or of one photo, says that a person has seen that the photo shows what `about` says. When the words
fit, the model does not look at it again, and it is `sure`. All that a look is not needed for is asked as ever: the licence, the
size, the shape, the words in `not`, and the country. A photo with another country named is refused, and one with none named is
never sure for a task with a country. One look is still taken when the task asks for what you did not tell: `must_show: person` without
`person: true`, or `not_seen`.

## Files and hooks

All of them may be left out. `photo` is a `PhotoFinder::Photo` with `photo.id` as you gave it.

| method | |
|---|---|
| `ready?` | `false`: it is not there now, as if not registered. Called for every search, so let it ask no network |
| `licences` | your names of licences that ask for no credit, beside `cc0` and `pdm`: `['our own']` |
| `file(photo)` | the bytes of the picture, when its address is not open to all; `nil`: take it from `url` or `path` |
| `small(photo)` | the bytes of a small copy; also what `PhotoFinder.small(photo)` gives for a candidate |
| `taken(photo, task)` | the photo has passed every check and is about to be given. `false`: it may not be, the next one is taken. An error counts as `false` |
| `released(photo, task)` | a photo taken is not used after all: another one came instead of it, or it could not be written |
| `refused(photo, task, reason)` | a photo of yours was passed by, and why, in words. It is waited for: put the work into a queue |
| `banned` | what no source and no bank may ever give: addresses of pages, or `{ page:, look: }`. Asked once in ten minutes. `candidates` keeps to it by the page, and by the look where that is known already |

## When it fails

A source never breaks a search. An error, silence longer than `within`, or an answer that is no Array is one line in the log, the
source rests for five minutes, and the next one is asked. The caller is not told to come later for its sake. The line has the
class of the error and the line of your code, never its text: that may hold a key.

A method that is silent is left behind, but its thread runs on: set time limits of your own on what you call. Several searches
may call one source at the same time, so keep nothing in its variables without a lock.

## Example: a folder

Beside each picture lies a file with its words: `cup.jpg` and `cup.yml` with `about`, `licence`, `author`.

```ruby
require 'photo_finder'
require 'yaml'

class FolderSource < PhotoFinder::Source
  def initialize(folder)
    @folder = File.expand_path(folder)
    super()
  end

  def ready? = File.directory?(@folder)

  def search(ask)
    wanted = ask.words.downcase.scan(/\w+/)
    rows = Dir[File.join(@folder, '*.jpg')].filter_map { |path| row(path) }
    found = rows.map { |row| [row, (row['about'].downcase.scan(/\w+/) & wanted).size] }
    found.select { |_, common| common.positive? }.sort_by { |_, common| -common }.map(&:first).first(ask.count)
  end

  private

  def row(path)
    told = "#{path.delete_suffix('.jpg')}.yml"
    return unless File.file?(told)

    YAML.safe_load_file(told).slice('about', 'licence', 'author', 'country').merge('path' => path)
  end
end
```

```ruby
PhotoFinder.config.sources.register(:folder, FolderSource.new('photos/ours'), priority: 10, checked: true)
PhotoFinder.find(see: 'cup of coffee').about['source']   # "folder"
```

## Example: an HTTP API with a key

The files need the key too, so the source gives them itself: no address with a key comes to the gem, and none is written down.

```ruby
require 'photo_finder'
require 'net/http'
require 'json'

class ApiSource < PhotoFinder::Source
  def initialize(base_url, key: ENV.fetch('MY_PHOTOS_KEY', nil))
    @base = base_url
    @key = key
    super()
  end

  def ready? = !@key.to_s.empty?
  def licences = ['our own']

  def search(ask)
    question = { q: ask.words, country: ask.country, shape: ask.shape, min_width: ask.min_width, limit: ask.count }
    rows = JSON.parse(get("/photos?#{URI.encode_www_form(question.compact)}"))
    rows.map do |row|
      { id: row['id'], page: row['page'], width: row['width'], height: row['height'], about: row['title'], tags: row['tags'],
        author: row['author'], licence: row['licence'], country: row['country'], person: row['people'] }
    end
  end

  def file(photo) = get("/photos/#{photo.id}/file")
  def small(photo) = get("/photos/#{photo.id}/preview")

  # Somebody else may have taken it in the meantime.
  def taken(photo, task) = send!(Net::HTTP::Put, "/photos/#{photo.id}/use?by=#{URI.encode_www_form_component(task.ident)}")
  def released(photo, _task) = send!(Net::HTTP::Delete, "/photos/#{photo.id}/use")

  private

  def get(path)
    answer = request(Net::HTTP::Get, path)
    raise "the photos answered #{answer.code}" unless answer.is_a?(Net::HTTPSuccess)

    answer.body
  end

  # false — 409, it may not be taken
  def send!(verb, path)
    answer = request(verb, path)
    return false if answer.is_a?(Net::HTTPConflict)
    raise "the photos answered #{answer.code}" unless answer.is_a?(Net::HTTPSuccess)

    true
  end

  def request(verb, path)
    address = URI(@base + path)
    Net::HTTP.start(address.host, address.port, use_ssl: address.scheme == 'https', open_timeout: 2, read_timeout: 4) do |http|
      http.request(verb.new(address, 'Authorization' => "Bearer #{@key}"))
    end
  end
end
```

```ruby
PhotoFinder.config.sources.register(:my_photos, ApiSource.new('https://photos.example.org/api'), priority: 10)
```

Without the variable `MY_PHOTOS_KEY` the source is not ready, and the search goes on as if it were not there.

## Testing

By hand, with a task the source has photos for:

```ruby
told = PhotoFinder.check_source(FolderSource.new('photos/ours'), see: 'cup of coffee')
told[:faults]   # ["photo 3: no licence"], [] when all is well
told[:photos]   # the photos as the search reads them
```

It reads the files of the first three photos when the source gives them itself. With `hooks: true` it calls the hooks as well, so a
photo is taken and released.

In RSpec, where the hooks are always called:

```ruby
require 'photo_finder/rspec'

RSpec.describe FolderSource do
  it_behaves_like 'a source of photos', see: 'cup of coffee' do
    let(:source) { described_class.new('spec/photos') }
  end
end
```

To see what a real search makes of it, turn the banks off with `config.banks = []` and look at `about`: `counts` says why photos were
passed by.

## A gem of its own

A source for others is a small gem:

1. Call it `photo_finder-<name>`, with `lib/photo_finder/<name>.rb` as its main file, and `spec.add_dependency 'photo_finder', '~> 0.6'`.
2. Put the class into a module of your own, not into `PhotoFinder`: a later version may take the name.
3. Do not register it when it is loaded. Let the application do so, for only it knows the priority and the key:
   `config.sources.register(:stock, Stock::Source.new, priority: 5)`.
4. Read the key in `initialize` from an argument, with a variable of the environment as the default, and tell of it in the README.
   Never write it into an address, a log or a photo.
5. Test it with `photo_finder/rspec` and recorded answers with no key in them.
