# frozen_string_literal: true

# Drops Ruby's warnings about code that isn't Grape's, such as a method a gem
# redefines: an example that prints fails, and a gem's release must not fail one.
module IgnoreGemWarnings
  OWN_CODE = %w[lib spec].map { |dir| "#{File.expand_path("../../#{dir}", __dir__)}/" }.freeze
  LOCATED = /\A(?<path>.+?):\d+: warning: /

  def warn(message, ...)
    path = message[LOCATED, :path]
    super if path.nil? || File.expand_path(path).start_with?(*OWN_CODE)
  end
end

Warning.singleton_class.prepend(IgnoreGemWarnings)
