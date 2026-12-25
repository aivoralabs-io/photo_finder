# frozen_string_literal: true

module PhotoFinder
  # The words of the page of keys and of the banks: locales/<language>.yml. One more language is one more file, there or in
  # a folder of the application: PhotoFinder::Texts.folders << 'config/photo_finder'.
  module Texts
    FIRST = 'en'

    @folders = [File.join(__dir__, 'locales')]
    @known = {}

    class << self
      attr_reader :folders

      def locales = files.keys

      # What a language does not say is said in English.
      def all(locale)
        path = files[locale.to_s] || files.fetch(FIRST)
        @known[path] ||= merged(YAML.safe_load_file(files.fetch(FIRST)), YAML.safe_load_file(path))
      end

      def page(locale) = all(locale).fetch('page')

      # { title:, purpose:, steps: [], fields: { name => title } }
      def bank(bank, locale)
        told = all(locale).fetch('banks').fetch(bank.key.to_s, {})
        { title: told['title'] || bank.title, purpose: told['purpose'].to_s, steps: Array(told['steps']),
          fields: bank.fields.to_h { [_1[:name], told.dig('fields', _1[:name]) || _1[:name]] } }
      end

      # The first language of a browser that we have.
      def choose(accepted)
        wanted = accepted.to_s.scan(/([a-z]{2,3})(?:-\w+)?\s*(?:;\s*q=([\d.]+))?/i)
        ordered = wanted.sort_by.with_index { |(_, weight), i| [-(weight || 1).to_f, i] }.map { _1.first.downcase }
        ordered.find { files.key?(_1) } || FIRST
      end

      private

      def files = folders.flat_map { Dir[File.join(_1, '*.yml')] }.to_h { [File.basename(_1, '.yml'), _1] }

      def merged(first, second)
        first.merge(second) { |_, one, other| one.is_a?(Hash) && other.is_a?(Hash) ? merged(one, other) : other }
      end
    end
  end
end
