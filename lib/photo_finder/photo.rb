# frozen_string_literal: true

module PhotoFinder
  # A photo of a bank before it is downloaded. licence: cc0, pdm, cc-by 4.0, cc-by-sa 4.0 or the name of the terms of the bank;
  # about: what the bank says of it, its title and tags; credit: what must be told beside it; path: the file of a library;
  # thumb: a small copy to show, where the bank has one; score: how sure it is that it shows what is asked, 0 to 1.
  Photo = Struct.new(:bank, :url, :thumb, :path, :width, :height, :author, :licence, :page, :about, :credit, :score,
                     keyword_init: true) do
    # From a row of the store or of the file beside a picture.
    def self.of(row)
      row = row.to_h.transform_keys(&:to_s)
      new(**members.to_h { [_1, row[_1.to_s]] })
    end

    # free for any use and asking for no credit
    def quiet? = credit.to_s.empty? && licence.to_s.match?(/\A(cc0|pdm|pixabay|public domain)\z/i)

    # free too, but the author and the licence must be told by the photo
    def captioned? = !credit.to_s.empty?

    def row = to_h.transform_keys(&:to_s).compact

    # What it is known by.
    def name = [page, url, path].find { !_1.to_s.empty? }
  end

  # The photos taken in one run, so that two tasks do not get one photo.
  class Taken
    def initialize(names = [])
      @names = names.to_set
      @lock = Mutex.new
    end

    def take!(name) = @lock.synchronize { @names.add?(name) }
    def free!(name) = @lock.synchronize { @names.delete(name) }
    def include?(name) = @lock.synchronize { @names.include?(name) }
  end
end
