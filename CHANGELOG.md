# Changelog

The format is that of [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), the versions follow
[Semantic Versioning](https://semver.org/).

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
