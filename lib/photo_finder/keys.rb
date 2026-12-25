# frozen_string_literal: true

module PhotoFinder
  # What is decided of the keys of each bank, and the way to change it. No value ever leaves it.
  module Keys
    # What a person gave cannot be kept. why: :empty, :wrong, :wrong_email or :nowhere.
    class Wrong < Error
      attr_reader :why

      def initialize(why)
        @why = why
        super("the key: #{why}")
      end
    end

    EMAIL = /\A[^\s@,]+@[^\s@,]+\.[^\s@,]+\z/
    LONGEST = 500

    module_function

    # :keyless — it needs none; :ready — it has all; :ignored — a person decided to do without it; :undecided — nobody has.
    def state(bank)
      return :keyless if bank.env.empty?
      return :ready if bank.missing.empty?

      ignored?(bank.key) ? :ignored : :undecided
    end

    # Those of the settings that ask for a key, in their order.
    def asked = named.select { _1.env.any? }

    # The banks of the settings that are not closed.
    def named
      names = PhotoFinder.config.banks.map(&:to_sym)
      Banks.all.select { names.include?(_1.key) && _1.closed.nil? }
    end

    def store = PhotoFinder.config.key_store

    # Keeps the values: { name => value }. An empty one of a field that may be empty is taken away.
    def save(bank, values)
      raise Wrong, :nowhere unless store

      given = bank.fields.to_h { |field| [field, values[field[:name]].to_s.strip] }
      raise Wrong, :empty if given.any? { |field, value| field[:needed] && value.empty? }

      given.reject { |_, value| value.empty? }.each { |field, value| fit!(field, value) }
      given.each { |field, value| value.empty? ? store.delete(field[:name]) : store.write(field[:name], value) }
      Rests.forget!(bank.key)
      ignore(bank.key, false) if ignored?(bank.key)
      true
    end

    # The bank gives the keys itself to whoever has a mail.
    def register(bank, email)
      raise Wrong, :nowhere unless store
      raise Wrong, :wrong_email unless bank.registers? && email.size <= LONGEST && email.match?(EMAIL)
      raise Wrong, :there if bank.missing.empty?

      save(bank, bank.register(email) || raise(Wrong, :not_registered))
    end

    def ignored?(key)
      return store.ignored?(key) if store.respond_to?(:ignored?)

      ignored.include?(key.to_s)
    end

    def ignore(key, whether)
      raise Wrong, :nowhere unless store
      return store.public_send(whether ? :ignore! : :unignore!, key) if %i[ignore! unignore!].all? { store.respond_to?(_1) }

      list = whether ? ignored | [key.to_s] : ignored - [key.to_s]
      list.empty? ? store.delete(KeyStore::IGNORED) : store.write(KeyStore::IGNORED, list.join(','))
    end

    def ignored = PhotoFinder.config.key(KeyStore::IGNORED).to_s.split(',').map(&:strip)

    def fit!(field, value)
      raise Wrong, :wrong if value.size > LONGEST || !value.match?(KeyStore::EnvFile::VALUE)
      raise Wrong, :wrong_email if field[:type] == :email && !value.match?(EMAIL)
    end
  end
end
