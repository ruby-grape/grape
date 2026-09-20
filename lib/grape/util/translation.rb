# frozen_string_literal: true

module Grape
  module Util
    module Translation
      FALLBACK_LOCALE = :en
      private_constant :FALLBACK_LOCALE
      # Sentinel returned by I18n when a key is missing (passed as the default:
      # value). Its +inspect+ names it in debug output.
      MISSING = Class.new { def inspect = 'Grape::Util::Translation::MISSING' }.new.freeze
      private_constant :MISSING

      private

      # Extra keyword args (**) are forwarded verbatim to I18n as interpolation
      # variables (e.g. +min:+, +max:+ from LengthValidator's Hash message).
      # Callers must not pass unintended keyword arguments — any extra keyword
      # will silently become an I18n interpolation variable.
      def translate(key, default: MISSING, scope: 'grape.errors.messages', locale: nil, **)
        return translate_from_snapshot(key, default:, scope:, **) if Grape.ractor?

        # A nil +locale:+ is I18n's current one, as if it were left out.
        message = ::I18n.translate(key, default:, scope:, locale:, **)
        return message unless message.equal?(MISSING)

        # Only a call without +default:+ gets here: I18n answers any other with
        # that default, so a miss falls back to the key's full path instead.
        scoped_key = [*Array(scope), key].join('.')
        return scoped_key if fallback_locale?(locale) || fallback_locale_unavailable?

        ::I18n.translate(key, default: scoped_key, scope:, locale: FALLBACK_LOCALE, **)
      end

      # Ractor mode answers from the frozen translations taken when the process
      # was finalized (see Grape::Util::Shareable), because I18n keeps its
      # configuration in class variables, which a non-main Ractor may not read.
      # The locale is the one that was default at that moment: choosing one per
      # request is what this trades away.
      def translate_from_snapshot(key, default:, scope:, **options)
        path = Array(scope).flat_map { |part| part.to_s.split('.') }.push(*key.to_s.split('.')).map!(&:to_sym)
        message = Grape::Util::Shareable.translations&.dig(*path)
        message = default.equal?(MISSING) ? path.join('.') : default if message.nil?
        interpolate(message, options)
      end

      # I18n's own interpolation reads I18n::RESERVED_KEYS, a constant a
      # non-main Ractor may not read, so Ractor mode fills the message with
      # Ruby's format instead. I18n accepts either +%{name}+ or +%<name>s+
      # placeholders and fills both; format only knows the second, so the
      # first is rewritten into it.
      def interpolate(message, options)
        return ::I18n.interpolate(message, options) unless Grape.ractor?
        return message unless message.is_a?(String) && options.any? && message.match?(/%[{<]/)

        format(message.gsub(/%\{(\w+)\}/) { "%<#{::Regexp.last_match(1)}>s" }, **options)
      end

      def fallback_locale?(locale)
        (locale || ::I18n.locale) == FALLBACK_LOCALE
      end

      def fallback_locale_unavailable?
        ::I18n.enforce_available_locales && !::I18n.available_locales.include?(FALLBACK_LOCALE)
      end
    end
  end
end
