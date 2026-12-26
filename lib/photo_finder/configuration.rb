# frozen_string_literal: true

require 'etc'
require 'logger'

module PhotoFinder
  # What the application sets; every setting has a value that works without it.
  class Configuration
    # seconds till a store that failed is tried again
    AGAIN = 60

    # key_store: where the page of keys keeps them: read(name), write(name, value), delete(name), see KeyStore; looked at
    #   first
    # keys: { 'PIXABAY_API_KEY' => '…' }, looked at next; then the environment
    # authenticate: a block given the request of the page of keys in an application; true — this person may enter. Without
    #   it the page is closed to all
    # on_attention: a block given the banks a person should decide of, see Guard
    # guard: false — nobody is asked for keys at the start; enough: so many banks of everyday things are to work
    # locale: the language of the page of keys; nil — that of the browser
    # store: the answers of the banks kept for a day and the rests of the banks: read(key), write(key, value, expires_in:),
    #   increment(key, by, expires_in:), delete(key) — that is, Rails.cache will do
    # folder: the folder of the store when none is given; nil — the memory of the process
    # banks: the order in which the banks are asked, by their keys; those left out are off
    # library: a block given the task; the pictures the application has already, tried before the banks:
    #   [{ 'path' => '/…/cup.jpg', 'page' => 'https://…', 'about' => 'coffee, cup', 'author' => …, 'licence' => … }]
    # sources: photos of your own, a library or another bank, and the order in which all are asked, see Sources:
    #   config.sources.register(:my_library, MyLibrary.new, priority: 10)
    # countries: { 'ukraine' => { towns: %w[drohobych], uk: %w[львів] } } or { … => [words] } — by what a source names a country,
    #   beside the names the gem brings, see Countries
    # exclude: words; a photo whose title or tags have one of them is refused
    # within: seconds for the banks asked together
    # limits: { pixabay: [[50, 60]] } — [[requests, seconds], …] instead of those the gem knows
    # max_bytes: the largest file taken; download_timeout: seconds for one file
    # pause: seconds between two downloads from one host; repeats: seconds before each repeat of one refused as too many
    # check: a block given the bytes and the extension of a file and, when it takes three, the Task; false, or a String that says
    #   why, — the next candidate is taken
    # user_agent: how the application calls itself to the banks: 'my-app/1.0 (+https://…)'; nil — the name and the page of the gem
    # sight: true — the pictures are looked at too, by a small model on this computer, see Sight; an object of your own may
    #   be given instead. false — by the words of the banks only; not set — true when PHOTO_FINDER_SIGHT=1
    # models: the folder of the model; glances: so many pictures are looked at for one task
    # sight_threads: of the processor for one picture; two take a tenth more of its time and half the time by the clock; 1 — for
    #   a small machine
    # wrap_thread: a block called around the work of each thread of the gem
    # resolver: a block given the name of a host, its addresses; nil — those of the system
    attr_accessor :keys, :key_store, :folder, :banks, :library, :countries, :exclude, :within, :limits, :max_bytes,
                  :download_timeout, :pause, :repeats, :logger, :check, :wrap_thread, :resolver, :user_agent, :sight, :models,
                  :glances, :sight_threads, :guard, :enough, :locale
    attr_reader :sources
    attr_writer :store, :authenticate, :on_attention

    def initialize
      @keys = {}
      @banks = Banks::ORDER
      @sources = Sources.new(self)
      @exclude = []
      @countries = {}
      @within = 8
      @limits = {}
      @max_bytes = 40 * 1024 * 1024
      @download_timeout = 30
      @pause = 0.2
      @repeats = [2, 5]
      @glances = 12
      @sight_threads = (Etc.nprocessors / 2).clamp(1, 2)
      @models = File.join(ENV.fetch('XDG_CACHE_HOME') { File.join(Dir.home, '.cache') }, 'photo_finder')
      @guard = true
      @enough = 2
      @logger = Logger.new($stderr, level: Logger::WARN)
      @lock = Mutex.new
    end

    def store
      @store || @lock.synchronize { @store ||= folder ? Store::Files.new(folder) : Store::Memory.new }
    end

    # The block is given the store. One that fails — a folder that cannot be written, a cache that is down — is told of once, and
    # the memory of the process is taken for a minute instead: the limits of the banks are kept all the same.
    def with_store(&)
      return yield(spare) if @broken && PhotoFinder.now < @broken

      begin
        yield store
      rescue StandardError => e
        PhotoFinder.log(:warn, "the store: #{e.class}, the memory of the process is taken instead") unless @told
        @told = true
        @broken = PhotoFinder.now + AGAIN
        yield(spare)
      end
    end

    # The sight, when it is on and ready.
    def eyes
      wanted = sight.nil? ? ENV['PHOTO_FINDER_SIGHT'] == '1' : sight
      return unless wanted

      require_relative 'sight'
      wanted == true ? Sight.ready : wanted
    end

    # With a block it is kept, without one it is given.
    def authenticate(&block) = block ? @authenticate = block : @authenticate
    def on_attention(&block) = block ? @on_attention = block : @on_attention

    # The value of a key, or nil. A store of keys that fails is no reason to stop: the environment is asked.
    def key(name)
      [-> { stored(name) }, -> { keys[name] }, -> { ENV.fetch(name, nil) }].each do |place|
        value = place.call.to_s.strip
        return value unless value.empty?
      end
      nil
    end

    private

    def spare = @lock.synchronize { @spare ||= Store::Memory.new }

    def stored(name)
      key_store&.read(name)
    rescue StandardError => e
      PhotoFinder.log(:warn, "the store of keys: #{e.class}")
      nil
    end
  end
end
