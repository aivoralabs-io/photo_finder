# Changelog

The format is that of [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), the versions follow
[Semantic Versioning](https://semver.org/).

## 0.6.2 - 2026-12-27

- Pixabay is asked with `safesearch`: photos not suitable for all ages no longer come as candidates.

## 0.6.1 - 2026-12-27

- A 403 of Cloudflare before a bank (`cf-mitigated: challenge`) is told as what it is: the key was not looked at. The bank rests for
  an hour, and the page of keys no longer calls the key wrong.
- Openverse: when a token is not taken before its time another one is asked for, once; before, the bank was left for an hour with
  the same token.
- Wikimedia Commons: one request at a time, as its rules ask of a program that is not signed in; 10 requests a minute while the
  application gives neither a page nor a mail in `user_agent` or `WIKIMEDIA_CONTACT`; a search that is too busy is asked once more after
  five seconds, not three times a second apart.

## 0.6.0 - 2026-12-26

- Sources of your own: `config.sources.register(:my_library, MyLibrary.new, priority: 10)` adds a library, a folder or another bank,
  a class with `search(ask)`, or a block. It may give the files itself, take part in the choice (`taken`, `released`, `refused`)
  and tell what may never come from anywhere (`banned`). See [docs/custom_sources.md](docs/custom_sources.md).
- Priorities, of the banks too: `config.sources.prioritize(:wikimedia, 5)`, `off`, `on`; the next tier is asked only when the one
  before has fewer good photos than `config.sources.enough`; `config.sources.together` asks all at once.
- `checked: true`: photos a person has looked at are not looked at by the model when their words fit; the licence, the size and the
  country are asked as ever.
- A source that fails or is silent is a line in the log and rests for five minutes; the search goes on.
- `PhotoFinder.check_source` and `require 'photo_finder/rspec'` try a source; `PhotoFinder.small(photo)` gives the small copy of a
  candidate.
- `about['source']`, `about['id']` and `about['checked']` of a photo of a source.

## 0.5.1 - 2026-12-26

- What a thing has with it is judged by the sight too: for *a shoe with a velcro strap* a laced one was sure, for all after *with*
  was left out. It still is for a person and for a place: *a man with a guitar*, *a room with wooden tables*.
- *Hook and loop* is known as the opposite of lace-up, as velcro is.

## 0.5.0 - 2026-12-26

- `country:` of a task and `config.countries`: photos whose source names the country come first, asked with its name; those that
  name another country do not come; one that names none is never sure. The gem brings the names of the countries. Only the words
  of the source and the place of shooting are asked, never a face, a skin or a look.
- A people named in `not` is looked for in the words of the source only, and no more in the picture.
- `Photo#place` and `about['place']`: the place of shooting, from GBIF, NASA, Smithsonian and Europeana.
- `must_show: person`: somebody must be seen on the picture, or named by the source when there is no sight; where it is not sure
  the photo is in doubt.
- `not_said:`: words the source may not have, never compared with the picture.
- `not_seen:`: strange things and your own ones; a picture nearer to a strange one is taken last and is never sure.
- `config.check` may take the task as the third argument, and answer with the reason of a refusal.
- `about['country']`, `about['country_by']` (the words that name it) and `about['counts']`: how many photos were passed by, and why.
- `--country` and `--must-show` of the command.

## 0.4.0 - 2026-12-26

- The sight chooses, and not only refuses: the likeliest pictures are looked at three at a time, and the nearest one is taken; a
  photo of a neighbour waits till the words of the neighbours were asked, a doubtful one till the very end.
- The feature of a thing is looked for by itself, against its opposite: rubber and leather, tall and short, grey and blue, a man
  and a woman, young and old, a person in a workshop and just a person. `opposites:` of the task tells your own. What is not
  seen makes the photo doubtful.
- `about['doubt']`: why it is not sure, in a few words.
- A look costs some 40 % less of the processor's time, but about twice as many pictures are looked at: the threads of the model
  sleep while they wait for each other, they turned idle before, and libvips, where it is, squeezes the picture. `config.sight_threads`: 2, or 1 on a small machine. What was seen in a picture is kept for a month, in the memory and in the
  store. The small copies are fetched side by side.
- The page of keys: `photo_finder keys` on your computer, `mount PhotoFinder::Engine` in an application of Rails. It gathers the
  keys one bank at a time, tries each, and lets a bank be ignored. In English and Ukrainian.
- The guard: after the start it tells once, in the log and by `config.on_attention`, that keys are missing.
- `config.key_store` is asked before `config.keys`; a refused key is told from a bank that does not answer; `Bank#check`,
  `#fields`, `#texts`, `#url` and `#register` for a page of your own. `photo_finder clean`.
- `config.glances` is now 12, it was 20.
- The sight installs itself on Ruby 3.2 too: the version of `tokenizers` asked for did not exist for it. The CI installs the gems
  of the sight on a clean Ruby 3.2 and 4.0.
- A store that cannot be written is told of once, and the memory of the process is taken instead: the limits of the banks are
  kept all the same.

## 0.3.0 - 2026-12-25

- Old pictures — scans, prints, black and white photos, those made before 1990 — lose to any photo of today, unless the task
  asks for old ones (`old`, `vintage`…, `kind: history`). That a photo has no colour is seen by its small copy.
- No two photos alike: besides the page, by their look (a perceptual hash) and by the series of one author. `used:` and
  `--used FILE` carry the list from run to run, for a site or for many. It takes the place of `taken:`.
- The sight, off by default: `PhotoFinder.sight = true` or `--sight` lets a small open model look at the pictures on this
  computer. What does not show the thing falls out, two pictures of one idea are not taken twice; `about['sure']` and
  `about['sight']` tell how sure it was. Its gems and its model come only when it is wanted: `photo_finder sight`.
- Converting, only when it is asked for: `convert: :webp` in the call or in the task, `--webp`, `PhotoFinder.convert`,
  `PhotoFinder.convert_all` and `photo_finder convert`. The raw file stays beside. It needs libvips with ruby-vips, or cwebp;
  finding needs neither.
- `PhotoFinder.find_many` and `--count`: so many different photos of one thing, or one of each scene.
- Of photos as good as each other the choice goes by the ident of the task, not by the order of the bank: the same one for the
  same task, another one for another.
- Pixabay is asked for 200 photos at once instead of 60, for the same one request.
- A single 403 is no more taken for a wrong key: the bank rests a minute and is asked again.

## 0.2.0 - 2026-12-25

The first version on RubyGems.org.

- The load is spread: for each search one bank is asked, the one with the most room left in its limits that finds things
  most often; the next one only when it had nothing good. A photo costs about a third fewer requests than when all were
  asked at once.
- A bank over its limit is passed by at once. A folder of tasks waits for the room (`--wait`, 180 seconds) instead of
  making gradients; `PhotoFinder.find` waits when told (`patience:`), else the result has `later?` and `wait`, in seconds.
- The limits are counted by a sliding window: 95 of each 100 requests can be used, and the limit is never exceeded.
- The reason of a gradient says whether nothing shows the thing or there was no room.
- What makes a thing what it is, and its colour, must be named; `context` for words of two meanings; what no site shows is
  never taken; a doubtful photo gives way to a sure one of a neighbour.
- `PhotoFinder.another` and `photo_finder another`: another photo instead of one that is not liked.
- `photo_finder banks`, `--without`, `config.user_agent`; the command tells the seconds and the requests to each bank.

## 0.1.0 - 2026-12-24

The first state, not published.

- A task in, the raw file of a picture out, always: the banks side by side, a photo judged by its title and tags, its file
  checked, and a gradient at the end.
- Pixabay, Openverse, Wikimedia Commons, Cleveland Museum of Art, The Met, Rijksmuseum, SMK, Smithsonian, Europeana,
  Wellcome Collection, NASA, GBIF and PhyloPic.
- The command `photo_finder find` for one task or a folder of them.
