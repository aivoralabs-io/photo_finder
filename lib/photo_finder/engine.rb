# frozen_string_literal: true

require_relative 'page'

module PhotoFinder
  # The page of keys in an application of Rails:
  #
  #   mount PhotoFinder::Engine => '/photo_finder'                      # config/routes.rb
  #   PhotoFinder.config.authenticate { |request| … }                   # who may enter; without it the page is a 404
  #
  # After the start the guard looks whether a person must be asked for keys, beside the start and never in its way.
  class Engine < ::Rails::Engine
    endpoint Page.new(Page::Guarded.new(production: -> { ::Rails.env.production? },
                                        request: ->(env) { ActionDispatch::Request.new(env) }))

    # The path it is mounted at, or nil.
    def self.path
      route = ::Rails.application.routes.routes.find { |one| one.app.respond_to?(:app) && one.app.app == self }
      route.path.spec.to_s if route
    end

    # A task of rake, such as a build of the assets, is no start of the application.
    def self.started? = !::Rails.env.test? && !(defined?(::Rake.application) && ::Rake.application.top_level_tasks.any?)

    config.after_initialize do
      next unless Engine.started?

      Thread.new do
        ::Rails.application.executor.wrap do
          Guard.call(where: Engine.path || 'photo_finder keys', once: ::Rails.cache)
        end
      rescue StandardError => e
        PhotoFinder.log(:warn, "the guard: #{e.class}")
      end
    end
  end
end
