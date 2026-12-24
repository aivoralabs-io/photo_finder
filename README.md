# photo_finder

Finds a free photo of a thing: a task in, the raw file of a picture out, always. Many banks of free photos are asked side by
side, each photo is judged by its title and tags, its file is checked, and its author, licence and page are written beside it.
When nothing is found, a calm gradient of the same shape and size is made. It works without a single key.

```sh
gem install photo_finder
photo_finder find --see "coffee cup" --out photos
```

```ruby
result = PhotoFinder.find(see: 'cup of coffee', not: %w[jug], shape: 'wide', min_width: 1200)
result.body       # the bytes, as the bank gave them
result.extension  # "jpg"
result.about      # bank, page, author, licence, credit, width, height, score, spares…
```

Not the one you want? `PhotoFinder.another('photos/cup.jpg')`, or `photo_finder another photos/cup.jpg`, puts the next one in
its place.

To keep the terms of each bank is the duty of whoever uses the gem.
