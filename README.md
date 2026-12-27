# photo_finder

Finds a free photo of a thing: a task in, the raw file of a picture out, always.

- **Thirteen banks, one call**: Pixabay, Openverse, Wikimedia Commons, museums, NASA, GBIF, PhyloPic.
- **Works without a key.** With the keys of Pixabay and Openverse, both free, it finds far more.
- **The photo is of the thing asked.** Each is judged by its title and tags: black shoes are not blue, shoe cream is not ice
  cream. A doubtful one gives way to the next, a broken or small file too.
- **Author, licence and page** are written beside every photo. By default only photos that need no credit are taken.
- **The limits of the banks are kept.** The load is spread over them; a bank without a key, over its limit or down is passed by.
- **Photos of your own first**: [your library or another bank](docs/custom_sources.md) is a class with one method.
- **Never empty hands**: when nothing is found, a calm gradient of the same shape and size, with the reason.
- **A small WebP when you ask for it**, in the same call: `convert: :webp`. Without it the file is as the bank gave it.
- Plain Ruby, no Rails; libvips is needed only to convert. Files are downloaded over https only, from public addresses only.

The photo is the file the bank gave, untouched, unless you ask for it [to be converted](#a-smaller-picture-for-a-site) too.

## The first photo

Ruby 3.2 or newer.

```sh
gem install photo_finder
photo_finder find --see "sunflowers painting" --out photos
```

```
sunflowers-painting: photos/sunflowers-painting.jpg (met, cc0, https://www.metmuseum.org/art/collection/search/…)
```

That needs no key, since museums need none. For things of every day get a key of [Pixabay](#pixabay), it takes two minutes:

```sh
export PIXABAY_API_KEY=...
photo_finder find --see "cup of coffee on a wooden table" --not jug,teapot --out photos
```

In a Gemfile:

```ruby
gem 'photo_finder'
```

## The task

Only `see` is needed. The words are in English, as the banks know it best.

```yaml
# tasks/shoes.yml
see: black leather derby shoes      # what must be seen
neighbours: [black dress shoes]     # what may stand for it when it is not found, in this order
not: [boots, wedding]               # what must not be there
context: [footwear, fashion]        # one of these must be named too: for a word of two meanings
shape: wide                         # wide (the default) | tall | square | any
min_width: 1200
min_height: 600
avoid: ['https://pixabay.com/…']    # pages of photos used already
kind: photo                         # or art | history | nature | space | silhouette, to ask the banks of it too
credit: false                       # true: photos whose author must be named are let in
opposites: {velcro: laces}          # with the sight: what is not to be seen instead of a word of see
country: ukraine                    # photos of this country first, none of another one, see below
must_show: person                   # somebody must be seen on it: a portrait of a mechanic is not one of an engine
not_said: [soldier]                 # words the source may not have; not is compared with the picture too, this is not
not_seen: {strange: [an american flag], own: [a room, a street]}   # with the sight, see below
convert: webp                       # a WebP too; or {to: webp, width: 1600, quality: 82}
colours: ['#7a5c3e']                # for the gradient
```

Say the thing and its colour first, the place after *on*, *in*, *at* or *with*: every noun of the thing and its colour must be
named by the bank, the place and words like *old* or *wooden* only make a photo better.

### The country

`country: ukraine` asks the banks with the name of the country first, then without it:

1. a photo whose source names the country comes before all others, and `about['country']` says so;
2. one whose source names another country does not come at all; when nothing is left, the reason of the gradient tells which;
3. one whose source names none may come when there is nothing else, and is never `sure`: *no country is named*.

**Only the words of the source are asked**: the title, the tags and `about['place']`, the place of shooting, which GBIF, NASA,
Smithsonian and Europeana tell apart from the tags. **Nobody is ever judged by the face, the skin, the hair or the clothes**, and a
photo proves nothing of who somebody is. A people named in `not` or `not_said` is looked for in the words of the source only, and
`not_seen` does not take one.

The gem knows the names of the countries, of their people and of the best known towns ([countries.yml](lib/photo_finder/countries.yml)),
and you add your own, in any language:

```ruby
config.countries = { 'ukraine' => { towns: %w[drohobych kosiv], uk: %w[Україна Львів] },   # or just a list
                     'atlantis' => %w[atlantis poseidonis] }                               # one more country
```

A country named in the words of the task itself counts for nothing: *french fries* are of anywhere. Such a search
takes about three times as many requests as one without a country; one without it costs what it did.

### What must be on it, and what must not

With [the sight](#the-sight) `must_show: person` looks whether somebody is on the picture: one with nobody does not come, one where
it is not sure is in doubt. Without the sight the source must name a person.

`not_seen` compares the picture with two lists, what is strange and what may be there. One nearer to a strange thing than to all of
your own (to any strange thing, without `own`) is left for the very end, is never `sure`, and its `doubt` says *seems to show: an
american flag*. It is for signs, streets, uniforms, money — things, not people. This is a doubt and not a refusal on purpose:
measured on 130 pictures only, two of three strange things were seen, banknotes the best, foreign letters and flags half of the time.

### Why this one

`about` tells enough to judge a run by it: `country` and `country_by`, the words of the source that name it (`["lviv"]`); `place`;
`sure` and `doubt`; and `counts`, how many photos met on the way were passed by or put off, and why, in a gradient too:

```json
{"another country is named": 14, "no country is named": 31, "nobody is seen on it": 5, "a word that is not wanted": 2}
```

## In Ruby

```ruby
require 'photo_finder'

result = PhotoFinder.find(see: 'cup of coffee', not: %w[jug], min_width: 1200)
result.body         # the bytes, as the bank gave them
result.extension    # "jpg"
result.about        # bank, page, author, licence, credit, width, height, score, spares…
result.placeholder? # true: a gradient, about['reason'] says why

PhotoFinder.find('tasks/shoes.yml', out: 'photos')   # writes photos/shoes.jpg and photos/shoes.yml
PhotoFinder.find_all('tasks', out: 'photos')         # every task of a folder, no photo twice
PhotoFinder.find_many(see: 'coffee', count: 15)      # fifteen different ones for one article
PhotoFinder.another('photos/shoes.jpg')              # you do not like it: the next one in its place
PhotoFinder.candidates(see: 'cup of coffee')         # up to nine photos to choose from, without a download
PhotoFinder.states                                   # the banks: which are on, which need a key, what they answered last
```

### No photo twice

Within one `find_all` or `find_many` no photo comes twice, nor two that look alike, nor two of one series. For a longer memory
give a list of the photos used, and the new ones are added to it:

```ruby
used = PhotoFinder::Used::Log.new('used.jsonl')      # a file; or an Array, or anything of yours with each and <<
PhotoFinder.find_all('tasks', out: 'photos', used: used)
PhotoFinder.find_many({ see: 'coffee', ident: 'article' }, used: used,
                      scenes: ['coffee beans in a sack', 'barista pouring milk', 'cup of coffee on a terrace'])
```

A row of the list is a Hash with `page`, `look`, `author` and `about`, or only the address of a page. Among photos that are as
good as each other the choice goes by the ident of the task: the same task gets the same photo, another one mostly another.

### A smaller picture for a site

Finding and converting are two steps, and the second one runs only when it is asked for, by the call or by `convert:` in one
task of a folder; the call wins over the task.

```ruby
result = PhotoFinder.find(see: 'cup of coffee', convert: :webp)     # 1600 wide, quality 82
result.body         # the WebP
result.raw.body     # the file of the bank
PhotoFinder.find(see: 'cup of coffee', convert: { to: :webp, width: 800, quality: 75 }, out: 'photos')
                    # photos/cup-of-coffee.webp, the raw .jpg and the .yml beside it

made = PhotoFinder.convert(bytes, to: :webp, width: 1600, quality: 82)   # bytes, the path of a file or a result
made.bytes, made.extension, made.width, made.height
PhotoFinder.convert('photos/cup.jpg', width: 1600, out: 'webp')          # writes webp/cup.webp and webp/cup.yml
PhotoFinder.convert_all('photos', out: 'webp', width: 1600)              # only what is new or changed
PhotoFinder.can_convert?
```

```sh
photo_finder find tasks --out photos --webp
photo_finder convert photos --out webp --width 1600
```

The picture never gets larger than it was and keeps its proportions; it is cut only when `width`, `height` and `crop: true` are
all given. It is turned as the camera says, in sRGB, without EXIF and the place it was taken at. `to` is `webp`, `jpg`, `png` or
`avif`; in go JPEG, PNG, WebP, GIF and TIFF up to 100 megapixels, never SVG. 55 photos of 19.9 MB became 10.1 MB in 5 seconds
at 1600 pixels, and 3.9 MB at 800.

It needs libvips and the gem `ruby-vips`, or for WebP alone the command `cwebp`:

```sh
apt install libvips42     # Debian, Ubuntu; on Alpine: apk add vips; on macOS: brew install vips
gem install ruby-vips
```

Finding works without them: `find` gives the raw file then and says why in `about['convert']`, only `PhotoFinder.convert` raises
`PhotoFinder::Convert::Missing`.

### The sight

Tags lie: a *suspension arm* may be a suspension bridge. One line lets a small open model
([SigLIP](https://huggingface.co/Xenova/siglip-base-patch16-224), Apache 2.0) look at the small copies of the photos and
compare them with your words, on your own processor; nothing is sent anywhere:

```ruby
PhotoFinder.sight = true
```

It is off by default, and then nothing of it is installed, fetched or loaded. When it is on, the gems `onnxruntime` and
`tokenizers` and the model, 213 MB, come by themselves at the first need, into `config.models` (`~/.cache/photo_finder`); till
they are there the search goes on by tags. In an application with Bundler, and in a Dockerfile, get them beforehand:

```sh
bundle exec photo_finder sight
```

What makes a thing this one — *rubber* boots, a *tall* glass, a *woman* — is asked for itself: the picture must be nearer to your
words than to the same words with the opposite. The usual opposites are known, `opposites:` in the task tells your own, and
`opposites: { old: [] }` takes one away. The pictures are looked at three at a time, the likeliest first, no more than
`config.glances` (12) for a task, till one surely shows the thing.

`about['sure']` tells whether it does, `about['doubt']` why not (*not seen: rubber*), `about['sight']` how near it is, -1 to 1:
look at those that are not sure. It takes some 0.5 GB of memory and a few looks for a photo, each a fraction of a second of one
processor, less with libvips than without; `config.sight_threads` (2, or 1 on a small machine) says how many threads look at one picture; what was seen is kept in your store for a month. An object of your own with `picture(bytes)` and `words(text)`, both giving a unit
vector, may take its place: `PhotoFinder.sight = MySight.new`.

### When the banks have no room

A bank over its limit is passed by, and the next one is asked. Only when none that has the thing has room, the result is a
gradient with `later?` true and `wait`, the seconds till there is room. Wait with `PhotoFinder.find(task, patience: 60)`,
or try again from a background job:

```ruby
class PhotoJob < ApplicationJob
  def perform(product)
    result = PhotoFinder.find(see: product.photo_words)
    return PhotoJob.set(wait: result.wait || 10.minutes).perform_later(product) if result.later?

    product.photo.attach(io: StringIO.new(result.body), filename: "photo.#{result.extension}")
    product.update!(photo_author: result.about['author'], photo_page: result.about['page'])
  end
end
```

(Count the tries in a job of your own: a bank may be down for long.) `later?` without `wait` means that a bank was down, refused
its key, or that no bank is on.

### Photos of your own

Your library, a folder or a bank the gem does not know is one class with `search`, asked before our banks, or after them:

```ruby
PhotoFinder.config.sources.register(:my_library, MyLibrary.new, priority: 10, checked: true)   # the banks have 0
PhotoFinder.config.sources.prioritize(:wikimedia, 5)
PhotoFinder.config.sources.off(:nasa)
```

The next ones are asked only when those before have too few good photos. A source that fails or is silent never breaks the search.
How to write, connect, test and share one: [docs/custom_sources.md](docs/custom_sources.md).

### Settings

```ruby
PhotoFinder.configure do |config|
  config.keys = { 'PIXABAY_API_KEY' => '…' }     # else the environment is read
  config.store = Rails.cache                     # answers of the banks for a day, and their limits
  config.banks -= %i[openverse nasa]             # do without these
  config.exclude = %w[cigarette alcohol]         # words no photo may have
  config.limits = { pixabay: [[50, 60]] }        # requests, seconds: your own limit of a bank
  config.user_agent = 'my-shop/1.0 (+https://…)' # how you call yourself to the banks
  config.countries = { 'ukraine' => %w[drohobych] }                 # more names of countries and towns
  config.check = ->(bytes, extension, task) { true }   # look at the file yourself; false or 'the reason': the next one
end
```

**Several processes** must share one store, or together they go over the limits. `config.folder = 'tmp/photo_finder'` serves the
processes of one computer; a cache such as `Rails.cache` those of many. It needs `read`, `write`, `delete` and `increment`, which
begins from nothing by itself. All settings: [configuration.rb](lib/photo_finder/configuration.rb).

## The command

```sh
photo_finder find tasks --out photos    # every *.yml of the folder; what was found before stays
photo_finder find --see coffee --count 15 --used used.jsonl
photo_finder another photos/shoes.jpg   # another one instead of it
photo_finder keys --env .env            # a page in the browser that gathers the keys, see below
photo_finder banks                      # which banks are on and which keys they need
photo_finder clean                      # throws away what it kept for more than a day
photo_finder find --help
```

`--env FILE` reads the keys from a file of lines `NAME=value`. A folder of tasks waits for the limits of the banks up to
`--wait` 180 seconds. At the end it tells the photos, the gradients, the seconds and the requests to each bank. A site of 55
photos took about two requests a photo, so the keys of Pixabay and Openverse together have room for up to 80 photos a minute.

## The keys

No key is needed to begin, but with those of Pixabay and Openverse far more is found. A page gathers them one bank at a time: a
few steps, a button to the page of the bank, *Paste and save*, and a small real request tells at once whether the key works. A
bank may be ignored, and taken back. The page is in English and Ukrainian, by the language of the browser.

**On your computer**

```sh
photo_finder keys --env .env
```

It opens in the browser, listens on 127.0.0.1 only and lets in whoever opens its address first, once. The keys go into the file
named, the other lines stay as they are, and the file is made readable for you alone. Ctrl+C when done.

**In an application of Rails**

```ruby
# config/routes.rb
mount PhotoFinder::Engine => '/photo_finder'

# config/initializers/photo_finder.rb
PhotoFinder.configure do |config|
  config.key_store = PhotoKeys.new                               # read(name), write(name, value), delete(name)
  config.authenticate { |request| Admin.enters?(request) }       # who may open the page
  config.on_attention { |banks| AdminMailer.keys(banks.map(&:title)).deliver_later }
end
```

Without `authenticate` the page is a 404 and the log says why; in production it is open over https only. A value is never sent
back, shown or logged. Keep the keys encrypted: that is up to your store. It is asked first, then `config.keys`, then the
environment. When it also has `ignored?(key)`, `ignore!(key)` and `unignore!(key)`, the banks that are ignored are kept there
too, otherwise their list is written under the name `PHOTO_FINDER_IGNORED`.

**The guard** looks after the start whether a person is needed: fewer than `config.enough` (2) banks of everyday things work, or
of some bank nobody has said whether to do without it. Then it writes one line to the log with the path of the page and calls
`on_attention`, once a week and not from each process. It asks no network and never holds or stops the start;
`config.guard = false` turns it off. The command says the same in one line.

**A page of your own** can be made of the same parts:

```ruby
bank = PhotoFinder.banks.first
bank.fields                            # [{ name: 'PIXABAY_API_KEY', type: :key, needed: true }]
bank.url                               # where the key is given
bank.texts(:en)                        # { title:, purpose:, steps: [], fields: { name => title } }
bank.check('PIXABAY_API_KEY' => key)   # :works, :refused or :no_answer; without values — those there are
bank.register('you@site.example')      # { name => value } or nil, where bank.registers?
```

## The banks

**To keep the terms of each bank is the duty of whoever uses the gem.** What stands here was read in December 2026; the terms
are at the links, and they change. The rights of people, brands and buildings in a photo are yours to think of as well.

| Bank | Good for | Key | Credit |
|---|---|---|---|
| [Pixabay](#pixabay) | things of every day | free, at once | not needed |
| [Openverse](#openverse) | things of every day | free, by one request | by the licence; a notice in your product |
| [Wikimedia Commons](#wikimedia-commons) | everything, asked last | none | by the licence |
| [Smithsonian](#smithsonian-open-access) | history, art, nature, space | free, by mail | not needed |
| [Europeana](#europeana) | history, art | free | by the rights of the item |
| [Museums](#museums) | art, history | none | not needed |
| [Wellcome Collection](#wellcome-collection) | history of medicine and science | none | by the licence |
| [NASA](#nasa) | space | none | always |
| [GBIF](#gbif) | plants, animals, mushrooms | none | by the licence |
| [PhyloPic](#phylopic) | silhouettes | none | by the licence |

Photos that need a credit are let in only with `credit: true` in the task; then show `about['credit']` beside the photo.

**To do without a bank** say so: `config.banks -= [:openverse]`, or `--without openverse` in the command. A bank whose key is not
given is simply off.

### Pixabay

Trades, food, people, interiors, nature. The most useful one, begin with it.

1. Make a free account: <https://pixabay.com/accounts/register/>
2. Signed in, open <https://pixabay.com/api/docs/>; the key stands beside the parameter `key`.
3. `PIXABAY_API_KEY=…`

- Base URL: `https://pixabay.com/api/`
- Limits: 100 requests in 60 seconds for a key. Answers must be kept for 24 hours, and the gem keeps them. **Systematic mass
  downloads are not allowed.** Links to their files may not be used for good: keep the photo yourself.
- Licence: [their own](https://pixabay.com/service/license-summary/), no credit needed; if you show the results of a search, say
  where they are from. The files are not to be sold as they are.

### Openverse

One search over many collections of open works.

1. There is no form, one request registers an application; its name must be unique:

   ```sh
   curl -X POST https://api.openverse.org/v1/auth_tokens/register/ -H 'Content-Type: application/json' \
     -d '{"name": "photos of my shop", "description": "Finds open photos for a shop", "email": "YOUR MAIL"}'
   ```
2. Keep `client_id` and `client_secret` of the answer, they are shown once.
3. Open the link in the letter that comes; till then the limits are very small.
4. `OPENVERSE_CLIENT_ID=…` and `OPENVERSE_CLIENT_SECRET=…`

- Base URL: `https://api.openverse.org/v1/`
- Limits: 100 requests a minute and 10,000 a day with a confirmed application, as its answers say; without one 10 searches a day.
- Its guard (Cloudflare) may refuse the address of a server with 403 before the key is looked at. The gem says so and asks again in an
  hour; only they can let the address in: openverse@wordpress.org.
- Licence: of each work. Without `credit` only CC0 and public domain are asked for. **Your product must say prominently that it
  uses Openverse** and that Openverse does not endorse it; copying the catalogue is forbidden
  ([terms](https://docs.openverse.org/terms_of_service.html)).

### Wikimedia Commons

Cities, food, crafts, machines, nature, history. It is slower, so it is asked when the others have nothing. No key.

- Base URL: `https://commons.wikimedia.org/w/api.php`
- Limits: 200 requests a minute for a program that says who it is, 10 for one that does not,
  one at a time. The gem does, a `user_agent` of your own without an address of a page or a mail does not; `WIKIMEDIA_CONTACT=…`,
  a mail or a page of yours, is added for them alone, as they ask.
- Licence: of each file ([how to reuse](https://commons.wikimedia.org/wiki/Commons:Reusing_content_outside_Wikimedia)).

### Smithsonian Open Access

Objects of the national museums of the USA: history, science, art, aircraft.

1. Ask for a key at <https://api.data.gov/signup/>
2. `SMITHSONIAN_API_KEY=…`

- Base URL: `https://api.si.edu/openaccess/api/v1.0/`
- Limits: 1,000 requests an hour for a key, the usual of api.data.gov.
- Licence: only CC0 is asked for, no credit needed ([questions and answers](https://www.si.edu/openaccess/faq)).

### Europeana

Heritage of Europe: art, old photographs, books, dress.

1. Make an account at <https://www.europeana.eu> and open *Manage API keys*: <https://www.europeana.eu/account/api-keys>
2. A personal key is given at once, for trying. For a service of yours ask there for a project key, they answer in 1 to 5
   working days.
3. `EUROPEANA_API_KEY=…`

- Base URL: `https://api.europeana.eu/record/v2/`
- Limits: no numbers are given; those of a personal key are small.
- Licence: the rights of each item; without `credit` only public domain and CC0
  ([terms](https://www.europeana.eu/en/rights/terms-of-use)).

### Museums

No key and no credit: only CC0 and public domain works are taken. The museums are glad to be named.

| Museum | Base URL | Limits | Terms |
|---|---|---|---|
| The Met, New York | `https://collectionapi.metmuseum.org/public/collection/` | 80 a second | [images](https://www.metmuseum.org/policies/image-resources) |
| Cleveland Museum of Art | `https://openaccess-api.clevelandart.org/api/` | none given | [open access](https://www.clevelandart.org/open-access) |
| Rijksmuseum, Amsterdam | `https://data.rijksmuseum.nl/` | none given | [policy](https://data.rijksmuseum.nl/policy/) |
| SMK, Copenhagen | `https://api.smk.dk/api/v1/` | none given | [SMK Open](https://www.smk.dk/en/article/smk-open/) |

### Wellcome Collection

History of science, medicine and daily life. No key.

- Base URL: `https://api.wellcomecollection.org/catalogue/v2/`. Limits: none given.
- Licence: of each picture; without `credit` only CC0 and public domain ([for developers](https://developers.wellcomecollection.org/)).

### NASA

Space and the Earth from above. No key.

- Base URL: `https://images-api.nasa.gov/`. Limits: none given.
- NASA must be named as the source, so it is asked only with `credit: true`. Nothing may look as if NASA endorsed you, and its
  insignia are not free ([rules](https://www.nasa.gov/nasa-brand-center/images-and-media/)).

### GBIF

Real photos of plants, animals and mushrooms, made by observers. No key.

- Base URL: `https://api.gbif.org/v1/`. Limits: none promised; many quick searches are slowed down.
- Licence: of each photo; without `credit` only CC0 and public domain ([terms](https://www.gbif.org/terms)).

### PhyloPic

Silhouettes of animals and plants: ask for a `silhouette of a wolf`. No key.

- Base URL: `https://api.phylopic.org/`. Limits: none given.
- Licence: of each picture ([usage](https://www.phylopic.org/articles/image-usage)).

### Why not the others

**Unsplash** by its API wants the photos shown from its own addresses, with a credit; **Pexels** gives out no new keys at present;
**Coverr** has videos, not photos. So they are not here. For photos of your own see [sources of your
own](docs/custom_sources.md); a class of the same kind as our banks, for an API with JSON and limits, may take a place among them:

```ruby
class Shelf < PhotoFinder::Bank
  about title: 'Our shelf', base_url: 'https://photos.example.org/api', env: %w[SHELF_KEY]

  def found(words, _task)
    json('/search', { q: words, key: value('SHELF_KEY') }).fetch('photos').map do |one|
      photo(url: one['file'], width: one['width'], height: one['height'], licence: 'cc0', page: one['page'], about: one['tags'])
    end
  end
end

PhotoFinder::Banks.register(Shelf)
PhotoFinder.configure { |config| config.banks = [:shelf, *config.banks] }
```

## Development

`bundle exec rspec` and `bundle exec rubocop`; the specs need no network and no key. `measure/` tells whether a change of the
judging made it better: it keeps the answers of the banks once and compares the photos chosen.

## Licence

[MIT](LICENSE) for the code. The photos have the licences of their authors.
