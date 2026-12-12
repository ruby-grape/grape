# frozen_string_literal: true

module Grape
  class Router
    # Grape-style path patterns for Mustermann: `:param`, `*splat`, `{name}` /
    # `{+splat}`, `( )` optionals, `|`, and an Integer digit-only constraint
    # (driven by Grape's `params` option).
    #
    # Inlined from the mustermann-grape gem (MIT) by namusyaka, Konstantin Haase
    # and Daniel Doubrovkine. Grape instantiates this class directly (see
    # {Grape::Router::Pattern}), so unlike the gem it is not registered as a
    # Mustermann `type: :grape`.
    class MustermannPattern < ::Mustermann::AST::Pattern
      supported_options :params

      # The source of #to_regexp, for the router to join into a union with the
      # other routes' (see BaseRoute#alternative).
      attr_reader :regexp_source

      # The source of #to_regexp as it reads a path holding no '%': the same
      # groups, matching the same substrings, without the alternatives
      # +uri_decode+ adds for each literal character's percent-encoding.
      #
      # Those alternatives cost the regexp engine the most: +/users+ compiles to
      # <tt>\/(?:u|%75)(?:s|%73)(?:e|%65)…</tt>, which it has to walk character
      # by character, while <tt>\/users</tt> is a literal it compares at once,
      # and lets a union of routes rule out a branch by its first characters.
      # The alternatives only ever match a '%', so without one in the path they
      # all fail, and leaving them out changes no match.
      #
      # Except one: +uri_decode+ also lets a literal space match a '+', which is
      # no percent-encoding. A pattern whose regexp spells a space anywhere -- a
      # literal one, or one inside a +requirements+ Regexp, inserted as it is --
      # answers #regexp_source here, rather than miss a '+' that one would
      # match.
      attr_reader :plain_source

      # Both sources are kept with the pattern, which Mustermann builds once for
      # a path and its options, so a router compiled again reads them rather
      # than building them again. The plain one is compiled from the tree
      # #to_regexp was just compiled from, rather than by a pattern of its own
      # built with +uri_decode: false+, which would parse the path a second
      # time, and grouped as #to_regexp's is, since a pattern with a '|'
      # compiles to alternatives. Of the options Grape passes, only +capture+
      # reaches the compiler: the parser reads +params+ off the pattern's own
      # options, and the tree it built for #to_regexp is the one compiled here.
      #
      # The param converters are read off that tree too, and memoized now:
      # Mustermann holds the tree in a weak cache only, and by the time the
      # router asks for them, through +identity_params?+ (see
      # BaseRoute#resolve_union_captures), it has been collected, so every
      # route's path would be parsed again.
      #
      # +uri_decode: true+ is Mustermann's default as well, named here because
      # #plain_source is defined against it. +cache: false+: Mustermann
      # memoizes what it matched in two ObjectSpace::WeakKeyMaps per pattern,
      # one for +match+ and one for +peek_match+. Grape calls neither -- it
      # matches through the compiled +to_regexp+, and the one method it does
      # reach Mustermann for, +params+, reads the captures straight off that
      # regexp without touching either map. Both were allocated per route and
      # never read.
      def initialize(string, capture: nil, uri_decode: true, cache: false, **)
        super
        @regexp_source = regexp.source.freeze
        plain = compile(capture:, uri_decode: false).source
        @plain_source = plain.include?(' ') ? @regexp_source : "\\A(?:#{plain})\\Z".freeze
        param_converters
      end

      on(nil, '?', ')') { |c| unexpected(c) }

      on('*') { |_c| scan(/\w+/) ? node(:named_splat, buffer.matched) : node(:splat) }
      on(':') do |_c|
        param_name = scan(/\w+/)
        # Integer params (declared via Grape's `params` option) match digits only;
        # any other capture matches a single path segment (anything but / ? # .).
        param_type = pattern.options.dig(:params, param_name, :type)
        constraint = param_type == 'Integer' ? /\d/ : '[^/?#.]'
        node(:capture, param_name, constraint:) { scan(/\w+/) }
      end
      on('\\') { |_c| node(:char, expect(/./)) }
      on('(') { |_c| node(:optional, node(:group) { read unless scan(')') }) }
      on('|') { |_c| node(:or) }

      on('{') do |_c|
        type = scan('+') ? :named_splat : :capture
        name = expect(/[\w.]+/)
        type = :splat if (type == :named_splat) && (name == 'splat')
        expect('}')
        node(type, name)
      end

      suffix('?') do |_c, element|
        node(:optional, element)
      end
    end
  end
end
