# frozen_string_literal: true

require 'shared/versioning_examples'

describe Grape::API do
  subject { Class.new(described_class) }

  let(:app) { subject }

  describe '.eager_load!' do
    around do |example|
      backend = I18n.backend
      I18n.backend = I18n::Backend::Simple.new
      example.run
    ensure
      I18n.backend = backend
    end

    it 'compiles the API that serves its requests' do
      subject.get('/x') { 'x' }

      compiled = subject.eager_load!

      expect(subject.compile!).to be(compiled)
    end

    # Mounting replays the app's setup, so a recorded call would run again.
    it 'does not add to the app setup' do
      subject.get('/x') { 'x' }
      subject.eager_load!
      I18n.reload!

      Class.new(described_class).mount(subject)

      expect(I18n.backend).not_to be_initialized
    end

    it 'reads the translations rather than leaving them to the first error' do
      subject.get('/x') { 'x' }

      subject.eager_load!

      expect(I18n.backend).to be_initialized
    end

    it 'is left out of compiling, so a first request that succeeds reads no translations' do
      subject.get('/x') { 'x' }

      get '/x'

      expect(last_response.status).to eq 200
      expect(I18n.backend).not_to be_initialized
    end

    it 'leaves the translations dropped by a later reload to the next lookup' do
      subject.get('/x') { 'x' }
      subject.eager_load!

      I18n.reload!

      expect(I18n.backend).not_to be_initialized
    end

    it 'reads the current locale of a backend that loads one locale at a time' do
      I18n.backend = I18n::Backend::LazyLoadable.new(lazy_load: true)
      subject.get('/x') { 'x' }

      subject.eager_load!

      expect(I18n.backend).to be_initialized
    end

    it 'eager loads a backend that is not a Simple one' do
      I18n.backend = I18n::Backend::Chain.new(I18n::Backend::Simple.new)
      subject.get('/x') { 'x' }

      subject.eager_load!

      expect(I18n.backend).to be_initialized
    end

    it 'still answers the first error in the message it is translated to' do
      subject.params { requires :id }
      subject.get('/x') { 'x' }
      subject.eager_load!

      get '/x'

      expect(last_response).to have_attributes(status: 400, body: 'id is missing')
    end

    it 'answers through a backend that cannot load eagerly' do
      simple = I18n.backend
      I18n.backend = Class.new do
        define_method(:translate) { |*args, **options| simple.translate(*args, **options) }
        define_method(:available_locales) { simple.available_locales }
      end.new
      subject.params { requires :id }
      subject.get('/x') { 'x' }
      subject.eager_load!

      get '/x'

      expect(last_response).to have_attributes(status: 400, body: 'id is missing')
    end
  end

  describe 'thread-safe (re)compilation' do
    # Regression: building the HEAD/OPTIONS/405 helper routes used to delete the
    # root-prefix/versioning keys from the shared class-level settings and
    # restore them in an ensure. A request served concurrently on another
    # instance during a runtime recompile could observe the missing keys (e.g.
    # via #cascade?). Compilation must not mutate the shared settings.
    it 'does not mutate the shared inheritable settings while (re)compiling' do
      subject.version 'v1', using: :path, cascade: false
      subject.get('/x') { 'x' }
      subject.compile!

      shared = subject.base_instance.inheritable_setting

      subject.change!
      subject.compile!

      expect(shared.version_options).to be_present
    end

    # Regression: #call and #recognize_path read @instance again after
    # compiling it, so a change! landing between the two reads (what `helpers`
    # and `mount` do on a live API) left them calling nil.
    it 'compiles to the instance so callers need not re-read @instance' do
      subject.get('/x') { 'x' }
      base = subject.base_instance

      compiled = base.compile!
      expect(compiled).to be_a(base)
      # Already compiled: must still hand back the instance rather than nil,
      # which is what lets #call and #recognize_path use the return value.
      expect(base.compile!).to be(compiled)
    end

    it 'serves the compiled instance when change! lands in the compile window' do
      subject.get('/x') { 'x' }
      base = subject.base_instance

      allow(base).to receive(:compile!).and_wrap_original do |original|
        original.call.tap { base.change! }
      end

      expect { subject.call(Rack::MockRequest.env_for('/x')) }.not_to raise_error
    end

    it 'recognizes a path when change! lands in the compile window' do
      subject.get('/x') { 'x' }
      base = subject.base_instance

      allow(base).to receive(:compile!).and_wrap_original do |original|
        original.call.tap { base.change! }
      end

      expect { subject.recognize_path('/x') }.not_to raise_error
    end
  end

  describe '.prefix' do
    it 'routes root through with the prefix' do
      subject.prefix 'awesome/sauce'
      subject.get do
        'Hello there.'
      end

      get 'awesome/sauce/'
      expect(last_response).to have_attributes(status: 200, body: 'Hello there.')
    end

    it 'routes through with the prefix' do
      subject.prefix 'awesome/sauce'
      subject.get :hello do
        'Hello there.'
      end

      get 'awesome/sauce/hello'
      expect(last_response.body).to eql 'Hello there.'

      get '/hello'
      expect(last_response).to be_not_found
    end

    it 'supports OPTIONS' do
      subject.prefix 'awesome/sauce'
      subject.get do
        'Hello there.'
      end

      options 'awesome/sauce'
      expect(last_response).to have_attributes(status: 204, body: be_blank)
    end

    it 'disallows POST' do
      subject.prefix 'awesome/sauce'
      subject.get

      post 'awesome/sauce'
      expect(last_response).to be_method_not_allowed
    end
  end

  describe '.version' do
    context 'when defined' do
      it 'returns version value' do
        subject.version 'v1'
        expect(subject.version).to eq('v1')
      end
    end

    context 'when not defined' do
      it 'returns nil' do
        expect(subject.version).to be_nil
      end
    end

    context 'when the options are given as a positional Hash' do
      it 'raises an ArgumentError and registers no version' do
        expect { subject.version 'v1', { using: :header, vendor: 'mycompany' } }
          .to raise_error(ArgumentError, '`version` takes its options as keyword arguments, not as a positional Hash')
        expect(subject.version).to be_nil
      end

      it 'raises an ArgumentError with a block' do
        expect { subject.version('v1', { using: :param }) { get('/hello') { 'hello' } } }
          .to raise_error(ArgumentError, /not as a positional Hash/)
        expect(subject.routes).to be_empty
      end

      it 'raises an ArgumentError when the Hash is the only argument' do
        expect { subject.version({ using: :header, vendor: 'mycompany' }) }
          .to raise_error(ArgumentError, /not as a positional Hash/)
      end

      it 'raises an ArgumentError when the Hash is in an Array of versions' do
        expect { subject.version ['v1', { using: :header, vendor: 'mycompany' }] }
          .to raise_error(ArgumentError, /not as a positional Hash/)
        expect(subject.version).to be_nil
      end
    end

    context 'with String, Symbol and Integer versions' do
      it 'registers each of them, Arrays of them included' do
        subject.version 'v1', :v2, [3, ['v4']]
        expect(subject.versions).to eq(%w[v1 v2 3 v4])
      end

      it 'serves an Integer version' do
        subject.version 2
        subject.get(:hello) { version }
        get '/2/hello'
        expect(last_response.body).to eq('2')
      end
    end

    {
      'nil' => nil,
      'a boolean' => true,
      'a Float, which drops its trailing zeros' => 1.10,
      'an empty String' => '',
      'an empty Symbol' => :'',
      'any other object' => Object.new
    }.each do |description, name|
      context "with #{description} as a version" do
        it 'raises an ArgumentError and registers no version' do
          expect { subject.version 'v1', name }
            .to raise_error(ArgumentError, "`version` takes non-empty String, Symbol or Integer versions, not `#{name.inspect}`")
          expect(subject.version).to be_nil
        end

        it 'raises an ArgumentError in an Array of versions' do
          expect { subject.version ['v1', [name]] }
            .to raise_error(ArgumentError, /not `#{Regexp.escape(name.inspect)}`\z/)
        end
      end
    end

    context 'with an empty Array of versions' do
      it 'raises an ArgumentError and registers no version' do
        expect { subject.version [[]] }.to raise_error(ArgumentError, '`version` needs at least one version')
        expect(subject.version).to be_nil
      end
    end

    context 'when header versioned and no format is set' do
      let(:content_types) { {} }

      before do
        content_types.each { |format, media_type| subject.content_type format, media_type }
        subject.version 'v1', using: :header, vendor: 'test'
        subject.get('/hello') { { hello: 'world' } }
      end

      it 'answers in the format the media type names' do
        get '/hello', {}, 'HTTP_ACCEPT' => 'application/vnd.test-v1+json'
        expect(last_response).to have_attributes(media_type: 'application/json', parse_json_body: { 'hello' => 'world' })
      end

      it 'still answers in the format the path extension names' do
        get '/hello.xml', {}, 'HTTP_ACCEPT' => 'application/vnd.test-v1+json'
        expect(last_response.media_type).to eq('application/xml')
      end

      context 'when the API declares JSON and XML' do
        let(:content_types) { { json: 'application/json', xml: 'application/xml' } }

        it 'answers in the one the media type names' do
          get '/hello', {}, 'HTTP_ACCEPT' => 'application/vnd.test-v1+xml'
          expect(last_response).to have_attributes(status: 200, media_type: 'application/xml')
        end
      end

      context 'when the API declares JSON and text' do
        let(:content_types) { { json: 'application/json', txt: 'text/plain' } }

        it 'answers a media type naming XML in the default format' do
          get '/hello', {}, 'HTTP_ACCEPT' => 'application/vnd.test-v1+xml'
          expect(last_response).to have_attributes(status: 200, media_type: 'text/plain')
        end
      end
    end
  end

  describe '.version using path' do
    it_behaves_like 'versioning' do
      let(:macro_options) do
        {
          using: :path
        }
      end
    end
  end

  describe '.version using param' do
    it_behaves_like 'versioning' do
      let(:macro_options) do
        {
          using: :param,
          parameter: 'apiver'
        }
      end
    end
  end

  describe '.version using header' do
    it_behaves_like 'versioning' do
      let(:macro_options) do
        {
          using: :header,
          vendor: 'mycompany',
          format: 'json'
        }
      end
    end
  end

  describe '.version using accept_version_header' do
    it_behaves_like 'versioning' do
      let(:macro_options) do
        {
          using: :accept_version_header
        }
      end
    end
  end

  describe '.represent' do
    it 'requires a :with option' do
      expect { subject.represent Object, with: 1 }.to raise_error(Grape::Exceptions::InvalidWithOptionForRepresent)
    end

    it 'adds the association to the :representations setting' do
      dummy_presenter_klass = Class.new
      represent_object = Class.new
      subject.represent represent_object, with: dummy_presenter_klass
      expect(subject.inheritable_setting.representations).to eq(represent_object => dummy_presenter_klass)
    end

    # Both the collection tests are duck-typed, and plenty of single objects
    # answer them, so a registered entity used to be skipped for those in favour
    # of the entity for whatever #first returned.
    context 'when the presented object also looks like a collection' do
      let(:entity) do
        Class.new do
          def self.represent(object, **)
            { presented: object.class.name.to_s }
          end
        end
      end

      def present_with(api, model, object, entity)
        api.format :json
        api.represent model, with: entity
        api.get('/') { present object }
      end

      def enumerable_object(element, klass)
        model = Class.new do
          include Enumerable

          def initialize(element, klass)
            @element = element
            @klass = klass
          end

          attr_reader :klass

          def each(&) = [@element].each(&)
          def to_json(*) = { name: 'x' }.to_json
        end
        model.new(element, klass)
      end

      it 'uses the entity registered for a Struct' do
        model = Struct.new(:name)
        present_with(subject, model, model.new('x'), entity)

        get '/'
        expect(last_response.parse_json_body).to eq('presented' => model.name.to_s)
      end

      it 'uses the entity registered for an Enumerable model' do
        model = Class.new do
          include Enumerable

          def each(&) = [1, 2].each(&)
        end
        present_with(subject, model, model.new, entity)

        get '/'
        expect(last_response.parse_json_body).to eq('presented' => model.name.to_s)
      end

      it 'uses the entity registered for an object exposing #klass' do
        model = Class.new do
          def klass = String
        end
        present_with(subject, model, model.new, entity)

        get '/'
        expect(last_response.parse_json_body).to eq('presented' => model.name.to_s)
      end

      it 'still resolves an array through its element class' do
        model = Class.new
        present_with(subject, model, [model.new], entity)

        get '/'
        expect(last_response.parse_json_body).to eq('presented' => 'Array')
      end

      # A relation resolves through #klass, so #first must not be reached.
      it 'does not call #first when the object resolves without it' do
        model = Class.new
        relation = Class.new do
          def initialize(klass) = (@klass = klass)
          attr_reader :klass

          def first = raise('#first should not have been called')
        end
        present_with(subject, model, relation.new(model), entity)

        expect { get '/' }.not_to raise_error
        expect(last_response.status).to eq(200)
      end

      # A #klass answering an instance is an association (belongs_to :klass),
      # not a relation's model Class: it names no entity to look up.
      it 'ignores a #klass that answers an instance, not a Class' do
        object = { name: 'x' }
        object.define_singleton_method(:klass) { Object.new }
        subject.format :json
        subject.get('/') { present object }

        get '/'
        expect(last_response).to have_attributes(status: 200, parse_json_body: { 'name' => 'x' })
      end

      # An Enumerable object whose #klass is unset (nil or an instance) must
      # not fall back to #first, or it would be presented with its elements'
      # entity instead of as itself.
      it 'does not fall back to #first when #klass is unset on an Enumerable object' do
        element_model = Class.new
        present_with(subject, element_model, enumerable_object(element_model.new, nil), entity)

        get '/'
        expect(last_response).to have_attributes(status: 200, parse_json_body: { 'name' => 'x' })
      end

      it 'does not fall back to #first when #klass answers an instance on an Enumerable object' do
        element_model = Class.new
        present_with(subject, element_model, enumerable_object(element_model.new, Object.new), entity)

        get '/'
        expect(last_response).to have_attributes(status: 200, parse_json_body: { 'name' => 'x' })
      end
    end
  end

  describe '.namespace' do
    it 'is retrievable and converted to a path' do
      internal_namespace = nil
      subject.namespace :awesome do
        internal_namespace = namespace
      end
      expect(internal_namespace).to eql('/awesome')
    end

    it 'comes after the prefix and version' do
      subject.prefix :rad
      subject.version 'v1', using: :path

      subject.namespace :awesome do
        get('/hello') { 'worked' }
      end

      get '/rad/v1/awesome/hello'
      expect(last_response.body).to eq('worked')
    end

    it 'cancels itself after the block is over' do
      subject.namespace :awesome do
        namespace
      end
      expect(subject.namespace).to eql('/')
    end

    it 'is stackable' do
      internal_namespace = nil
      internal_second_namespace = nil
      subject.namespace :awesome do
        internal_namespace = namespace
        namespace :rad do
          internal_second_namespace = namespace
        end
      end
      expect(internal_namespace).to eq('/awesome')
      expect(internal_second_namespace).to eq('/awesome/rad')
    end

    it 'accepts path segments correctly' do
      inner_namespace = nil
      subject.namespace :members do
        namespace '/:member_id' do
          inner_namespace = namespace
          get '/' do
            params[:member_id]
          end
        end
      end
      get '/members/23'
      expect(last_response.body).to eq('23')
      expect(inner_namespace).to eq('/members/:member_id')
    end

    it 'is callable with nil just to push onto the stack' do
      subject.namespace do
        version 'v2', using: :path
        get('/hello') { 'inner' }
      end
      subject.get('/hello') { 'outer' }

      get '/v2/hello'
      expect(last_response.body).to eq('inner')
      get '/hello'
      expect(last_response.body).to eq('outer')
    end

    %w[group resource resources segment].each do |als|
      it "`.#{als}` is an alias" do
        inner_namespace = nil
        subject.__send__(als, :awesome) do
          inner_namespace = namespace
        end
        expect(inner_namespace).to eq '/awesome'
      end
    end

    # A route declared directly in a scope keeps the settings declared above
    # it. One declared in a namespace used to take them as the API ended up,
    # so a `version` or `format` declared after the namespace reached it too.
    context 'with a setting declared after it' do
      it 'keeps the version declared above it' do
        subject.version 'v1', using: :path
        subject.namespace(:a) { get { 'a' } }
        subject.version 'v2', using: :path
        subject.namespace(:b) { get { 'b' } }

        expect { get '/v1/a' }.to output(
          'Grape: since 4.2.0, GET /:version/a no longer takes the `version` declared after a namespace it is in ' \
          "(see UPGRADING.md). Declare settings above the namespaces they apply to.\n"
        ).to_stderr
        expect(last_response.body).to eq('a')
        get '/v2/a'
        expect(last_response).to be_not_found
        get '/v2/b'
        expect(last_response.body).to eq('b')
      end

      it 'keeps the format declared above it, as a route declared directly in the scope does' do
        subject.get(:top) { 'top' }
        subject.namespace(:a) { get { 'a' } }
        subject.format :json
        subject.namespace(:b) { get { 'b' } }

        expect { get '/a' }.to output(
          'Grape: since 4.2.0, GET /a no longer takes the `format` and `default_error_formatter` declared after a namespace it is in ' \
          "(see UPGRADING.md). Declare settings above the namespaces they apply to.\n"
        ).to_stderr
        expect(last_response.content_type).to eq('text/plain')
        get '/top'
        expect(last_response.content_type).to eq('text/plain')
        get '/b'
        expect(last_response.content_type).to eq('application/json')
      end

      it 'keeps the prefix declared above it, however deep it is nested' do
        subject.prefix :api
        subject.route_param(:id) { namespace(:comments) { get { params[:id] } } }
        subject.prefix :other

        expect { get '/api/7/comments' }.to output(%r{\AGrape: since 4\.2\.0, GET /api/:id/comments no longer takes the `prefix`}).to_stderr
        expect(last_response.body).to eq('7')
        get '/other/7/comments'
        expect(last_response).to be_not_found
      end

      # A content type registered on its own used to narrow the formats of
      # every namespace declared above it, which then refused a plain request.
      it 'keeps the content types declared above it' do
        subject.namespace(:a) { get { 'a' } }
        subject.content_type :xml, 'application/xml'

        get '/a'
        expect(last_response.body).to eq('a')
      end

      it 'keeps two routes that differ only in the version they took' do
        subject.version 'v1', using: :path
        subject.namespace { get(:hello) { 'v1' } }
        subject.version 'v2', using: :path
        subject.namespace { get(:hello) { 'v2' } }

        expect { get '/v1/hello' }.to output(%r{GET /:version/hello no longer takes the `version`}).to_stderr
        expect(last_response.body).to eq('v1')
        get '/v2/hello'
        expect(last_response.body).to eq('v2')
      end

      it 'keeps the settings declared above the namespace an API is mounted in' do
        mounted = Class.new(described_class) { get(:hello) { 'hello' } }
        subject.namespace(:inner) { mount mounted }
        subject.format :json

        expect { get '/inner/hello' }.to output(%r{\AGrape: since 4\.2\.0, GET /inner/hello no longer takes the `format`}).to_stderr
        expect(last_response.content_type).to eq('text/plain')
      end

      it 'still takes the settings of the API it is mounted in' do
        subject.format :json
        subject.mount Class.new(described_class) { namespace(:inner) { get { 'inner' } } }

        get '/inner'
        expect(last_response.content_type).to eq('application/json')
      end

      it 'does not warn about a setting the namespace declares itself' do
        subject.namespace(:a) do
          default_error_status 418
          get { error!('a') }
        end
        subject.default_error_status 419

        expect { get '/a' }.not_to output.to_stderr
        expect(last_response.status).to eq(418)
      end

      it 'does not warn about a registration declared after it, which still reaches it' do
        subject.namespace(:a) { get { raise 'boom' } }
        subject.rescue_from(:all) { error!('rescued', 500) }

        expect { get '/a' }.not_to output.to_stderr
        expect(last_response.body).to eq('rescued')
      end
    end
  end

  describe '.call' do
    # Mounting replays the app's setup, so a recorded call would run again.
    it 'does not add to the app setup' do
      calls = 0
      subject.get('/') { calls += 1 }

      subject.call(Rack::MockRequest.env_for('/'))
      Class.new(described_class).mount(subject)

      expect(calls).to eq(1)
    end
  end

  describe '.route_param' do
    it 'adds a parameterized route segment namespace' do
      subject.namespace :users do
        route_param :id do
          get do
            params[:id]
          end
        end
      end

      get '/users/23'
      expect(last_response.body).to eq('23')
    end

    it 'defines requirements with a single hash' do
      subject.namespace :users do
        route_param :id, requirements: /[0-9]+/ do
          get do
            params[:id]
          end
        end
      end

      get '/users/michael'
      expect(last_response).to be_not_found
      get '/users/23'
      expect(last_response).to be_successful
    end

    context 'with param type definitions' do
      it 'is used by passing to options' do
        subject.namespace :route_param do
          route_param :foo, type: Integer do
            get { params.to_json }
          end
        end
        get '/route_param/1234'
        expect(last_response.body).to eq('{"foo":1234}')
      end
    end

    # A requirement given as a Class or a Symbol Mustermann knows constrains
    # the match the way a Regexp does and converts the captured value with it,
    # so the endpoint is handed an Integer or a Date rather than a String.
    context 'with a capture type as the requirement' do
      it 'converts the captured value' do
        subject.namespace :users do
          route_param :id, requirements: Integer do
            get { { id: params[:id], type: params[:id].class.to_s }.to_json }
          end
        end

        get '/users/23'
        expect(last_response.body).to eq('{"id":23,"type":"Integer"}')
      end

      it 'constrains what the route matches' do
        subject.namespace :users do
          route_param :id, requirements: Integer do
            get { params[:id].to_json }
          end
        end

        get '/users/michael'
        expect(last_response).to be_not_found
        get '/users/23'
        expect(last_response).to be_successful
      end

      it 'converts with a capture type named as a Symbol' do
        subject.namespace :events do
          route_param :on, requirements: :date do
            get { { on: params[:on].to_s, type: params[:on].class.to_s }.to_json }
          end
        end

        get '/events/2020-01-02'
        expect(last_response.body).to eq('{"on":"2020-01-02","type":"Date"}')
        get '/events/nope'
        expect(last_response).to be_not_found
      end

      it 'refuses a Hash, which route_param has no use for' do
        expect do
          subject.namespace :users do
            route_param :id, requirements: { id: Integer } do
              get { params[:id].to_json }
            end
          end
        end.to raise_error(ArgumentError, /route_param :`id` constrains :`id`/)
      end

      # The declared type still owns what the endpoint sees: validation runs
      # after the router, on the value the converter produced.
      it 'is still coerced to the type the params block declares' do
        subject.namespace :users do
          params { requires :id, type: String }
          route_param :id, requirements: Integer do
            get { { id: params[:id], type: params[:id].class.to_s }.to_json }
          end
        end

        get '/users/23'
        expect(last_response.body).to eq('{"id":"23","type":"String"}')
      end
    end

    context 'with a non-ascii segment' do
      it 'tags the param as UTF-8 rather than leaving it binary' do
        subject.route_param :id do
          get { params[:id].encoding.name }
        end

        get '/caf%C3%A9'
        expect(last_response.body).to eq('UTF-8')
      end

      it 'tags every captured segment' do
        subject.namespace :a do
          route_param :one do
            route_param :two do
              get { [params[:one].encoding.name, params[:two].encoding.name].join(',') }
            end
          end
        end

        get '/a/caf%C3%A9/th%C3%A9'
        expect(last_response.body).to eq('UTF-8,UTF-8')
      end

      it 'tags a splat capture' do
        subject.get('/files/*path') { params[:path].encoding.name }

        get '/files/a/b/caf%C3%A9'
        expect(last_response.body).to eq('UTF-8')
      end

      # An unnamed splat captures into an Array rather than a String.
      it 'tags every element of an unnamed splat capture' do
        subject.get('/files/*') { params[:splat].map { |s| s.encoding.name }.join(',') }

        get '/files/caf%C3%A9'
        expect(last_response.body).to eq('UTF-8')
      end

      # A path param used to arrive binary while the same value arrived UTF-8
      # through the query string, so an API's own declaration disagreed with
      # itself depending on where the value came from.
      it 'compares equal to the utf-8 literal the API declares' do
        subject.params { requires :id, type: String, values: ['café'] }
        subject.route_param :id do
          get { 'matched' }
        end

        get '/caf%C3%A9'
        expect(last_response).to have_attributes(status: 200, body: 'matched')
      end

      it 'leaves the bytes untouched' do
        subject.route_param :id do
          get { params[:id] }
        end

        get '/caf%C3%A9'
        expect(last_response.body.b).to eq('caf%C3%A9'.b.gsub('%C3%A9', "\xC3\xA9".b))
      end
    end
  end

  describe '.route' do
    it 'allows for no path' do
      subject.namespace :votes do
        get do
          'Votes'
        end
        post do
          'Created a Vote'
        end
      end

      get '/votes'
      expect(last_response.body).to eql 'Votes'
      post '/votes'
      expect(last_response.body).to eql 'Created a Vote'
    end

    it 'handles empty calls' do
      subject.get '/'
      get '/'
      expect(last_response.body).to eql ''
    end

    describe 'root routes should work with' do
      before do
        subject.format :txt
        subject.content_type :json, 'application/json'
        subject.formatter :json, ->(object, _env) { object }
        def subject.enable_root_route!
          get('/') { 'root' }
        end
      end

      shared_examples_for 'a root route' do
        it 'returns root' do
          expect(last_response.body).to eql 'root'
        end
      end

      describe 'path versioned APIs' do
        before do
          subject.version version, using: :path
          subject.enable_root_route!
        end

        context 'when a single version provided' do
          let(:version) { 'v1' }

          context 'without a format' do
            before do
              versioned_get '/', 'v1', using: :path
            end

            it_behaves_like 'a root route'
          end

          context 'with a format' do
            before do
              get '/v1/.json'
            end

            it_behaves_like 'a root route'
          end
        end

        context 'when array of versions provided' do
          let(:version) { %w[v1 v2] }

          context 'when v1' do
            before do
              versioned_get '/', 'v1', using: :path
            end

            it_behaves_like 'a root route'
          end

          context 'when v2' do
            before do
              versioned_get '/', 'v2', using: :path
            end

            it_behaves_like 'a root route'
          end
        end
      end

      context 'when header versioned APIs' do
        before do
          subject.version 'v1', using: :header, vendor: 'test'
          subject.enable_root_route!
          versioned_get '/', 'v1', using: :header, vendor: 'test'
        end

        it_behaves_like 'a root route'
      end

      context 'when header versioned APIs with multiple headers' do
        before do
          subject.version %w[v1 v2], using: :header, vendor: 'test'
          subject.enable_root_route!
        end

        context 'when v1' do
          before do
            versioned_get '/', 'v1', using: :header, vendor: 'test'
          end

          it_behaves_like 'a root route'
        end

        context 'when v2' do
          before do
            versioned_get '/', 'v2', using: :header, vendor: 'test'
          end

          it_behaves_like 'a root route'
        end
      end

      context 'param versioned APIs' do
        before do
          subject.version 'v1', using: :param
          subject.enable_root_route!
          versioned_get '/', 'v1', using: :param
        end

        it_behaves_like 'a root route'
      end

      context 'when Accept-Version header versioned APIs' do
        before do
          subject.version 'v1', using: :accept_version_header
          subject.enable_root_route!
          versioned_get '/', 'v1', using: :accept_version_header
        end

        it_behaves_like 'a root route'
      end

      context 'unversioned APIss' do
        before do
          subject.enable_root_route!
          get '/'
        end

        it_behaves_like 'a root route'
      end
    end

    it 'allows for multiple paths' do
      subject.get(['/abc', '/def']) do
        'foo'
      end

      get '/abc'
      expect(last_response.body).to eql 'foo'
      get '/def'
      expect(last_response.body).to eql 'foo'
    end

    context 'format' do
      before do
        dummy_class = Class.new do
          def to_json(*_rest)
            'abc'
          end

          def to_txt
            'def'
          end
        end

        subject.get('/abc') do
          dummy_class.new
        end
      end

      it 'allows .json' do
        get '/abc.json'
        expect(last_response).to have_attributes(status: 200, body: 'abc') # json-encoded symbol
      end

      it 'allows .txt' do
        get '/abc.txt'
        expect(last_response).to have_attributes(status: 200, body: 'def') # raw text
      end
    end

    it 'allows for format without corrupting a param' do
      subject.get('/:id') do
        { 'id' => params[:id] }
      end

      get '/awesome.json'
      expect(last_response.body).to eql '{"id":"awesome"}'
    end

    it 'allows for format in namespace with no path' do
      subject.namespace :abc do
        get do
          ['json']
        end
      end

      get '/abc.json'
      expect(last_response.body).to eql '["json"]'
    end

    it 'allows for multiple verbs' do
      subject.route(%i[get post], '/abc') do
        'hiya'
      end

      subject.endpoints.first.routes.each do |route|
        expect(route.path).to eql '/abc(.:format)'
      end

      get '/abc'
      expect(last_response.body).to eql 'hiya'
      post '/abc'
      expect(last_response.body).to eql 'hiya'
    end

    objects = ['string', :symbol, 1, -1.1, {}, [], true, false, nil].freeze
    %i[put post].each do |verb|
      context verb.to_s do
        objects.each do |object|
          it "allows a(n) #{object.class} json object in params" do
            subject.format :json
            subject.__send__(verb) do
              env[Grape::Env::API_REQUEST_BODY]
            end
            __send__ verb, '/', object.to_json, 'CONTENT_TYPE' => 'application/json'
            expect(last_response).to have_attributes(status: eq(verb == :post ? 201 : 200), body: eql(object.to_json))
            expect(last_request.params).to eql({})
          end

          it 'stores input in api.request.input' do
            subject.format :json
            subject.__send__(verb) do
              env[Grape::Env::API_REQUEST_INPUT]
            end
            __send__ verb, '/', object.to_json, 'CONTENT_TYPE' => 'application/json'
            expect(last_response).to have_attributes(status: eq(verb == :post ? 201 : 200), parse_json_body: object.to_json)
          end

          context 'chunked transfer encoding' do
            it 'stores input in api.request.input' do
              subject.format :json
              subject.__send__(verb) do
                env[Grape::Env::API_REQUEST_INPUT]
              end
              __send__ verb, '/', object.to_json, 'CONTENT_TYPE' => 'application/json', 'HTTP_TRANSFER_ENCODING' => 'chunked'
              expect(last_response).to have_attributes(status: eq(verb == :post ? 201 : 200), parse_json_body: object.to_json)
            end
          end
        end
      end
    end

    it 'allows for multipart paths' do
      subject.route(%i[get post], '/:id/first') do
        'first'
      end

      subject.route(%i[get post], '/:id') do
        'ola'
      end
      subject.route(%i[get post], '/:id/first/second') do
        'second'
      end

      get '/1'
      expect(last_response.body).to eql 'ola'
      post '/1'
      expect(last_response.body).to eql 'ola'
      get '/1/first'
      expect(last_response.body).to eql 'first'
      post '/1/first'
      expect(last_response.body).to eql 'first'
      get '/1/first/second'
      expect(last_response.body).to eql 'second'
    end

    it 'allows for :any as a verb' do
      subject.route(:any, '/abc') do
        'lol'
      end

      %w[get post put delete options patch].each do |m|
        __send__(m, '/abc')
        expect(last_response.body).to eql 'lol'
      end
    end

    # RFC 10008: QUERY is a safe, idempotent method whose content carries the
    # query, so the body is parsed the way POST's is while the response keeps
    # GET's default 200.
    describe 'the QUERY method' do
      before do
        subject.format :json
        subject.params { requires :q, type: String }
        subject.query('/search') { { found: params[:q] } }
      end

      def query_request(body, content_type: 'application/json')
        custom_request 'QUERY', '/search', {}, 'CONTENT_TYPE' => content_type, input: body
      end

      it 'reads the query from the request content' do
        query_request '{"q":"grape"}'

        expect(last_response).to have_attributes(status: 200, body: '{"found":"grape"}')
      end

      it 'validates the parsed content' do
        query_request '{}'

        expect(last_response).to have_attributes(status: 400, body: '{"error":"q is missing"}')
      end

      it 'rejects content sent without a content-type' do
        custom_request 'QUERY', '/search', {}, input: '{"q":"grape"}'

        expect(last_response).to have_attributes(status: 400, body: '{"error":"The QUERY method requires a content-type."}')
      end

      it 'rejects an unsupported content-type' do
        query_request '{"q":"grape"}', content_type: 'application/x-yaml'

        expect(last_response.status).to eq(415)
      end

      it 'is listed in the Allow header alongside the other verbs' do
        subject.get('/search') { 'get' }

        put '/search'
        expect(last_response.headers['Allow']).to eql 'OPTIONS, QUERY, GET, HEAD'
      end
    end

    it 'allows for catch-all in a namespace' do
      subject.namespace :nested do
        get do
          'root'
        end

        get 'something' do
          'something'
        end

        route :any, '*path' do
          'catch-all'
        end
      end

      get 'nested'
      expect(last_response.body).to eql 'root'

      get 'nested/something'
      expect(last_response.body).to eql 'something'

      get 'nested/missing'
      expect(last_response.body).to eql 'catch-all'

      post 'nested'
      expect(last_response.body).to eql 'catch-all'

      post 'nested/something'
      expect(last_response.body).to eql 'catch-all'
    end

    verbs = %w[post get head delete put options patch]
    verbs.map { |verb| [verb, verbs - [verb]] }.each do |verb, other_verbs|
      it "allows and properly constrain a #{verb.upcase} method" do
        subject.__send__(verb, '/example') do
          verb
        end
        __send__(verb, '/example')
        expect(last_response.body).to eql verb == 'head' ? '' : verb
        # Call it with all methods other than the properly constrained one.
        other_verbs.each do |other_verb|
          __send__(other_verb, '/example')
          expected_rc = if other_verb == 'options' then 204
                        elsif other_verb == 'head' && verb == 'get' then 200
                        else
                          405
                        end
          expect(last_response.status).to eql expected_rc
        end
      end
    end

    it 'returns a 201 response code for POST by default' do
      subject.post('example') do
        'Created'
      end

      post '/example'
      expect(last_response).to have_attributes(status: 201, body: 'Created')
    end

    it 'returns a 405 for an unsupported method with an X-Custom-Header' do
      subject.before { header 'X-Custom-Header', 'foo' }
      subject.get 'example' do
        'example'
      end
      put '/example'
      expect(last_response).to have_attributes(status: 405, body: '405 Not Allowed', headers: include('X-Custom-Header' => 'foo'))
    end

    it 'runs only the before filter on 405 bad method' do
      subject.namespace :example do
        before            { header 'X-Custom-Header', 'foo' }

        before_validation { raise 'before_validation filter should not run' }
        after_validation  { raise 'after_validation filter should not run' }
        after             { raise 'after filter should not run' }

        params { requires :only_for_get }
        get
      end

      post '/example'
      expect(last_response).to have_attributes(status: 405, headers: include('X-Custom-Header' => 'foo'))
    end

    it 'runs before filter exactly once on 405 bad method' do
      already_run = false
      subject.namespace :example do
        before do
          raise 'before filter ran twice' if already_run

          already_run = true
          header 'X-Custom-Header', 'foo'
        end

        get
      end

      post '/example'
      expect(last_response).to have_attributes(status: 405, headers: include('X-Custom-Header' => 'foo'))
    end

    it 'runs all filters and body with a custom OPTIONS method' do
      subject.namespace :example do
        before            { header 'X-Custom-Header-1', 'foo' }

        before_validation { header 'X-Custom-Header-2', 'foo' }
        after_validation  { header 'X-Custom-Header-3', 'foo' }
        after             { header 'X-Custom-Header-4', 'foo' }

        options { 'yup' }
        get
      end

      options '/example'
      expect(last_response).to have_attributes(status: 200, body: 'yup', headers: include('X-Custom-Header-1' => 'foo', 'X-Custom-Header-2' => 'foo', 'X-Custom-Header-3' => 'foo', 'X-Custom-Header-4' => 'foo'))
      expect(last_response.headers['Allow']).to be_nil
    end

    context 'when format is xml' do
      it 'returns a 405 for an unsupported method' do
        subject.format :xml
        subject.get 'example' do
          'example'
        end

        put '/example'
        expect(last_response).to have_attributes(status: 405, body: <<~XML)
          <?xml version="1.0" encoding="UTF-8"?>
          <error>
            <message>405 Not Allowed</message>
          </error>
        XML
      end
    end

    context 'when accessing env' do
      it 'returns a 405 for an unsupported method' do
        subject.before do
          _customheader1 = headers['X-Custom-Header']
          _customheader2 = env['HTTP_X_CUSTOM_HEADER']
        end
        subject.get 'example' do
          'example'
        end
        put '/example'
        expect(last_response).to have_attributes(status: 405, body: '405 Not Allowed')
      end
    end

    specify '405 responses includes an Allow header specifying supported methods' do
      subject.get 'example' do
        'example'
      end
      subject.post 'example' do
        'example'
      end
      put '/example'
      expect(last_response.headers['Allow']).to eql 'OPTIONS, GET, POST, HEAD'
    end

    # Regression: a route declared with a verb outside Grape::HTTP_SUPPORTED_METHODS
    # was listed in Allow but never compiled into the router's optimized map, so
    # the resource advertised a method it answered with 405.
    specify 'serves a method listed in the Allow header but outside the standard verbs' do
      subject.get 'example' do
        'example'
      end
      subject.route :purge, 'example' do
        'purged'
      end

      custom_request 'PURGE', '/example'
      expect(last_response).to have_attributes(status: 200, body: 'purged')

      put '/example'
      expect(last_response.headers['Allow']).to eql 'OPTIONS, GET, PURGE, HEAD'
    end

    specify '405 responses includes an Content-Type header' do
      subject.get 'example' do
        'example'
      end
      subject.post 'example' do
        'example'
      end
      put '/example'
      expect(last_response.content_type).to eql 'text/plain'
    end

    describe 'adds an OPTIONS route that' do
      before do
        subject.before            { header 'X-Custom-Header', 'foo' }
        subject.before_validation { header 'X-Custom-Header-2', 'bar' }
        subject.after_validation  { header 'X-Custom-Header-3', 'baz' }
        subject.after             { header 'X-Custom-Header-4', 'bing' }
        subject.params { requires :only_for_get }
        subject.get 'example' do
          'example'
        end
        subject.route :any, '*path' do
          error! :not_found, 404
        end
        options '/example'
      end

      it 'returns a 204' do
        expect(last_response).to be_no_content
      end

      it 'has an empty body' do
        expect(last_response.body).to be_blank
      end

      it 'has an Allow header' do
        expect(last_response.headers['Allow']).to eql 'OPTIONS, GET, HEAD'
      end

      it 'calls before hook' do
        expect(last_response.headers['X-Custom-Header']).to eql 'foo'
      end

      it 'does not call before_validation hook' do
        expect(last_response.headers.key?('X-Custom-Header-2')).to be false
      end

      it 'does not call after_validation hook' do
        expect(last_response.headers.key?('X-Custom-Header-3')).to be false
      end

      it 'calls after hook' do
        expect(last_response.headers['X-Custom-Header-4']).to eq 'bing'
      end

      it 'has no Content-Type' do
        expect(last_response.content_type).to be_nil
      end

      it 'has no Content-Length' do
        expect(last_response.content_length).to be_nil
      end
    end

    describe 'when a resource routes by POST, GET, PATCH, PUT, and DELETE' do
      before do
        subject.namespace :example do
          get do
            'example'
          end

          patch do
            'example'
          end

          post do
            'example'
          end

          delete do
            'example'
          end

          put do
            'example'
          end
        end
        options '/example'
      end

      describe 'it adds an OPTIONS route for namespaced endpoints that' do
        it 'returns a 204' do
          expect(last_response).to be_no_content
        end

        it 'has an empty body' do
          expect(last_response.body).to be_blank
        end

        it 'has an Allow header' do
          expect(last_response.headers['Allow']).to eql 'OPTIONS, GET, PATCH, POST, DELETE, PUT, HEAD'
        end
      end
    end

    describe 'adds an OPTIONS route for namespaced endpoints that' do
      before do
        subject.before { header 'X-Custom-Header', 'foo' }
        subject.namespace :example do
          before { header 'X-Custom-Header-2', 'foo' }

          get :inner do
            'example/inner'
          end
        end
        options '/example/inner'
      end

      it 'returns a 204' do
        expect(last_response).to be_no_content
      end

      it 'has an empty body' do
        expect(last_response.body).to be_blank
      end

      it 'has an Allow header' do
        expect(last_response.headers['Allow']).to eql 'OPTIONS, GET, HEAD'
      end

      it 'calls the outer before filter' do
        expect(last_response.headers['X-Custom-Header']).to eql 'foo'
      end

      it 'calls the inner before filter' do
        expect(last_response.headers['X-Custom-Header-2']).to eql 'foo'
      end

      it 'has no Content-Type' do
        expect(last_response.content_type).to be_nil
      end

      it 'has no Content-Length' do
        expect(last_response.content_length).to be_nil
      end
    end

    describe 'adds a 405 Not Allowed route that' do
      before do
        subject.before { header 'X-Custom-Header', 'foo' }
        subject.post :example do
          'example'
        end
        get '/example'
      end

      it 'returns a 405' do
        expect(last_response).to be_method_not_allowed
      end

      it 'contains error message in body' do
        expect(last_response.body).to eq '405 Not Allowed'
      end

      it 'has an Allow header' do
        expect(last_response.headers['Allow']).to eql 'OPTIONS, POST'
      end

      it 'has a X-Custom-Header' do
        expect(last_response.headers['X-Custom-Header']).to eql 'foo'
      end
    end

    # The route answering 405 captures no version, so the path versioner reads
    # it off the path, past the prefix and the mount path in front of it.
    describe 'a 405 Not Allowed route under path versioning' do
      it 'is reached behind a prefix' do
        subject.prefix :api
        subject.version 'v1', using: :path
        subject.get(:example) { 'example' }
        post '/api/v1/example'

        expect(last_response).to be_method_not_allowed
      end

      it 'is reached under a mount path' do
        versioned = Class.new(described_class) do
          version 'v1', using: :path
          get(:example) { 'example' }
        end
        subject.mount versioned => '/mounted'
        post '/mounted/v1/example'

        expect(last_response).to be_method_not_allowed
      end
    end

    describe 'when hook behaviour is controlled by attributes on the route' do
      before do
        subject.before do
          error!('Access Denied', 401) unless route.options[:secret] == params[:secret]
        end

        subject.namespace 'example' do
          before do
            error!('Access Denied', 401) unless route.options[:namespace_secret] == params[:namespace_secret]
          end

          desc 'it gets with secret', secret: 'password'
          get { status(params[:id] == '504' ? 200 : 404) }

          desc 'it post with secret', secret: 'password', namespace_secret: 'namespace_password'
          post
        end
      end

      context 'when HTTP method is not defined' do
        let(:response) { delete('/example') }

        it 'responds with a 405 status' do
          expect(response).to be_method_not_allowed
        end
      end

      context 'when HTTP method is defined with attribute' do
        let(:response) { post('/example?secret=incorrect_password') }

        it 'responds with the defined error in the before hook' do
          expect(response).to be_unauthorized
        end
      end

      context 'when HTTP method is defined and the underlying before hook expectation is not met' do
        let(:response) { post('/example?secret=password&namespace_secret=wrong_namespace_password') }

        it 'ends up in the endpoint' do
          expect(response).to be_unauthorized
        end
      end

      context 'when HTTP method is defined and everything is like the before hooks expect' do
        let(:response) { post('/example?secret=password&namespace_secret=namespace_password') }

        it 'ends up in the endpoint' do
          expect(response).to be_created
        end
      end

      context 'when HEAD is called for the defined GET without the secret' do
        let(:response) { head('/example?id=504') }

        it 'responds with 401 because before expectations in before hooks are not met' do
          expect(response).to be_unauthorized
        end
      end

      context 'when HEAD is called for the defined GET with the secret' do
        let(:response) { head('/example?id=504&secret=password') }

        it 'responds with 200 because before hooks are not called' do
          expect(response).to be_successful
        end
      end
    end

    context 'allows HEAD on a GET request that' do
      before do
        subject.get 'example' do
          'example'
        end
        subject.route :any, '*path' do
          error! :not_found, 404
        end
        head '/example'
      end

      it 'returns a 200' do
        expect(last_response).to be_successful
      end

      it 'has an empty body' do
        expect(last_response.body).to eql ''
      end
    end

    it 'overwrites the default HEAD request' do
      subject.head 'example' do
        error! 'nothing to see here', 400
      end
      subject.get 'example' do
        'example'
      end
      head '/example'
      expect(last_response).to be_bad_request
    end

    it 'answers HEAD to a mounted Rack app without a body' do
      subject.mount ->(_env) { [200, { 'content-type' => 'text/plain' }, ['mounted']] } => '/rack'
      head '/rack'
      expect(last_response).to have_attributes(status: 200, body: be_empty)
    end

    it 'answers HEAD without the body a middleware inserted ahead of the others gives' do
      overwriter = Class.new(Grape::Middleware::Base) do
        def after
          [200, { 'content-type' => 'text/plain' }, ['Overwritten.']]
        end
      end
      subject.insert 0, overwriter
      subject.get('example') { 'example' }
      head '/example'
      expect(last_response).to have_attributes(status: 200, body: be_empty)
    end
  end

  context 'do_not_route_head!' do
    before do
      subject.do_not_route_head!
      subject.get 'example' do
        'example'
      end
    end

    it 'options does not contain HEAD' do
      options '/example'
      expect(last_response).to have_attributes(status: 204, body: '', headers: include('Allow' => 'OPTIONS, GET'))
    end

    it 'does not allow HEAD on a GET request' do
      head '/example'
      expect(last_response).to be_method_not_allowed
    end
  end

  context 'do_not_route_options!' do
    before do
      subject.do_not_route_options!
      subject.get 'example' do
        'example'
      end
    end

    it 'does not create an OPTIONS route' do
      options '/example'
      expect(last_response).to be_method_not_allowed
    end

    it 'does not include OPTIONS in Allow header' do
      options '/example'
      expect(last_response).to have_attributes(status: 405, headers: include('Allow' => 'GET, HEAD'))
    end
  end

  describe '.compile!' do
    let(:base_instance) { app.base_instance }

    before do
      allow(base_instance).to receive(:compile!).and_return(:compiled!)
    end

    it 'returns compiled!' do
      expect(app.__send__(:compile!)).to eq(:compiled!)
    end
  end

  # .override_all_methods! redefines every method of the base instance on the
  # class itself, so that calling one records a setup step to replay on each
  # mounted instance. The NON_OVERRIDABLE names it leaves out are forwarded to
  # the base instance. Anything defined after the class was created, since the
  # list is taken when it is, is recorded through .method_missing.
  describe 'class methods answered by the base instance' do
    it 'answers a name kept off the class' do
      expect(subject.base_instance?).to be(true)
      expect(subject.top_level_setting).to be(subject.base_instance.top_level_setting)
    end

    context 'when Grape::API::Instance gains a method after the class was created' do
      after { Grape::API::Instance.singleton_class.remove_method(:added_by_a_plugin) }

      it 'answers it too' do
        api = Class.new(described_class)
        Grape::API::Instance.singleton_class.define_method(:added_by_a_plugin) { :plugged }

        expect(api).to respond_to(:added_by_a_plugin)
        expect(api.added_by_a_plugin).to eq(:plugged)
      end
    end
  end

  describe 'filters' do
    it 'adds a before filter' do
      subject.before { @foo = 'first' }
      subject.before { @bar = 'second' }
      subject.get('/') { "#{instance_variable_get(:@foo)} #{instance_variable_get(:@bar)}" }

      get '/'
      expect(last_response.body).to eql 'first second'
    end

    it 'runs a filter declared below the route in its scope after the ones above it (#1331)' do
      subject.before { @foo = 'first' }
      subject.get('/') { "#{instance_variable_get(:@foo)} #{instance_variable_get(:@bar)}" }
      subject.before { @bar = 'second' }

      expect { get '/' }.to output(%r{\AGrape: since 4\.2\.0, GET / also goes through what is declared below it in the same scope: `before`}).to_stderr
      expect(last_response.body).to eql 'first second'
    end

    context 'with a before filter on a namespace' do
      subject do
        Class.new(described_class) do
          get('/') { "root - #{@foo if @foo}" }

          namespace :blah do
            before { @foo = 'foo' }

            get('/') { "blah - #{@foo}" }

            namespace :bar do
              get('/') { "blah - bar - #{@foo}" }
            end
          end
        end
      end

      it 'adds a before filter to current and child namespaces only' do
        get '/'
        expect(last_response.body).to eql 'root - '
        get '/blah'
        expect(last_response.body).to eql 'blah - foo'
        get '/blah/bar'
        expect(last_response.body).to eql 'blah - bar - foo'
      end
    end

    context 'with after_validation filters setting instance variables' do
      subject do
        Class.new(described_class) do
          after_validation { @foo = "first #{params[:id]}:#{params[:id].class}" }
          after_validation { @bar = 'second' }
          params do
            requires :id, type: Integer
          end
          get('/') { "#{@foo} #{@bar}" }
        end
      end

      it 'adds a after_validation filter' do
        get '/', id: '32'
        expect(last_response.body).to eql "first 32:#{integer_class_name} second"
      end
    end

    it 'adds a after filter' do
      calls = []
      subject.after { calls << :first }
      subject.after { calls << :second }
      subject.get '/' do
        @var ||= 'default'
      end

      get '/'
      expect(calls).to contain_exactly(:first, :second)
      expect(last_response.body).to eql 'default'
    end

    it 'calls all filters when validation passes' do
      calls = []

      subject.params do
        requires :id, type: Integer
      end
      subject.resource ':id' do
        before { calls << :before }

        before_validation { calls << :before_validation }
        after_validation { calls << :after_validation }
        after { calls << :after }

        get do
          'got it'
        end
      end

      get '/123'
      expect(calls).to contain_exactly(:before, :before_validation, :after_validation, :after)
      expect(last_response).to have_attributes(status: 200, body: 'got it')
    end

    it 'calls only before filters when validation fails' do
      calls = []

      subject.params do
        requires :id, type: Integer, values: [1, 2, 3]
      end
      subject.resource ':id' do
        before { calls << :before }

        before_validation { calls << :before_validation }
        after_validation { calls << :after_validation }
        after { calls << :after }

        get do
          'got it'
        end
      end

      get '/4'
      expect(calls).to contain_exactly(:before, :before_validation)
      expect(last_response).to have_attributes(status: 400, body: 'id does not have a valid value')
    end

    it 'calls filters in the correct order' do
      calls = []

      subject.params do
        requires :id, type: Integer
      end
      subject.resource ':id' do
        before { calls << :before }

        before_validation { calls << :before_validation }
        after_validation { calls << :after_validation }
        after { calls << :after }

        get do
          'got it'
        end
      end

      get '/123'
      expect(calls).to eq(%i[before before_validation after_validation after])
      expect(last_response).to have_attributes(status: 200, body: 'got it')
    end
  end

  context 'format' do
    before do
      subject.get('/foo') { 'bar' }
    end

    it 'sets content type for txt format' do
      get '/foo'
      expect(last_response.content_type).to eq('text/plain')
    end

    # Unlike middleware, filters and rescue handlers, settings such as the
    # format apply to the routes declared below them only.
    it 'keeps the format of a route declared above it' do
      subject.format :json

      expect { get '/foo' }.not_to output.to_stderr
      expect(last_response.content_type).to eq('text/plain')
    end

    it 'does not set Cache-Control' do
      get '/foo'
      expect(last_response.headers[Rack::CACHE_CONTROL]).to be_nil
    end

    it 'sets content type for xml' do
      subject.get('/hash') { { foo: 'bar' } }
      get '/hash.xml'
      expect(last_response).to have_attributes(status: 200, content_type: 'application/xml')
    end

    it 'sets content type for json' do
      get '/foo.json'
      expect(last_response.content_type).to eq('application/json')
    end

    it 'sets content type for serializable hash format' do
      get '/foo.serializable_hash'
      expect(last_response.content_type).to eq('application/json')
    end

    it 'sets content type for binary format' do
      get '/foo.binary'
      expect(last_response.content_type).to eq('application/octet-stream')
    end

    it 'returns raw data when content type binary' do
      image_filename = 'grape.png'
      file = File.binread(image_filename)
      subject.format :binary
      subject.get('/binary_file') { File.binread(image_filename) }
      get '/binary_file'
      expect(last_response).to have_attributes(content_type: 'application/octet-stream', body: eq(file))
    end

    context 'when the format has no formatter of its own' do
      it 'answers a body that is not a String with a 500' do
        subject.format :binary
        subject.get('/hash') { { a: 1 } }
        get '/hash'
        expect(last_response).to have_attributes(status: 500, body: include('cannot convert Hash to binary'))
      end

      it 'answers a body that is not a String in the default format when the client chose the format' do
        subject.content_type :json, 'application/json'
        subject.content_type :csv, 'text/csv'
        subject.default_format :json
        subject.get('/hash') { { a: 1 } }
        get '/hash.csv'
        expect(last_response).to have_attributes(status: 200, media_type: 'application/json', parse_json_body: { 'a' => 1 })
      end
    end

    it 'returns the content of the file with file' do
      file_content = 'This is some file content'
      test_file = Tempfile.new('test')
      test_file.write file_content
      test_file.rewind

      subject.get('/file') { stream test_file }
      get '/file'
      expect(last_response).to have_attributes(content_length: 25, content_type: 'text/plain', body: eq(file_content))
    end

    it 'streams the content of the file with stream' do
      test_stream = Enumerator.new do |blk|
        blk.yield 'This is some'
        blk.yield ' file content'
      end

      # A scope of its own, so that the middleware leaves the context's route alone.
      subject.namespace do
        use ChunkedResponse
        get('/stream') { stream test_stream }
      end
      get '/stream', {}, 'HTTP_VERSION' => 'HTTP/1.1', Rack::SERVER_PROTOCOL => 'HTTP/1.1'

      expect(last_response).to have_attributes(
        content_type: 'text/plain',
        content_length: nil,
        headers: include(Rack::CACHE_CONTROL => 'no-cache', 'Transfer-Encoding' => 'chunked'),
        body: "c\r\nThis is some\r\nd\r\n file content\r\n0\r\n\r\n"
      )
    end

    it 'sets content type for error' do
      subject.get('/error') { error!('error in plain text', 500) }
      get '/error'
      expect(last_response.content_type).to eql 'text/plain'
    end

    it 'sets content type for json error' do
      subject.format :json
      subject.get('/error') { error!('error in json', 500) }
      get '/error.json'
      expect(last_response).to have_attributes(status: 500, content_type: 'application/json')
    end

    it 'sets content type for xml error' do
      subject.format :xml
      subject.get('/error') { error!('error in xml', 500) }
      get '/error'
      expect(last_response).to have_attributes(status: 500, content_type: 'application/xml')
    end

    it 'includes extension in format' do
      subject.get(':id') { params[:format] }

      get '/baz.bar'
      expect(last_response).to have_attributes(status: 200, body: 'bar')
    end

    it 'does not include extension in id' do
      subject.format :json
      subject.get(':id') { params }

      get '/baz.bar'
      expect(last_response).to be_not_found
    end

    context 'with a custom content_type' do
      let(:declare_errors) { ->(_api) {} }

      before do
        subject.content_type :custom, 'application/custom'
        subject.formatter :custom, ->(_object, _env) { 'custom' }
        declare_errors.call(subject)

        subject.get('/custom') { 'bar' }
        subject.get('/error') { error!('error in custom', 500) }
      end

      it 'sets content type' do
        get '/custom.custom'
        expect(last_response.content_type).to eql 'application/custom'
      end

      it 'sets content type for error' do
        get '/error.custom'
        expect(last_response.content_type).to eql 'application/custom'
      end

      context 'with a default error formatter' do
        let(:declare_errors) { ->(api) { api.default_error_formatter :json } }

        it 'labels an error with the format the default error formatter renders' do
          get '/error.custom'
          expect(last_response).to have_attributes(content_type: 'application/json', parse_json_body: { 'error' => 'error in custom' })
        end

        context 'when the API declares its own media type for that format' do
          let(:declare_errors) do
            lambda do |api|
              api.content_type :json, 'application/vnd.api+json'
              api.default_error_formatter :json
            end
          end

          it 'labels an error with that media type' do
            get '/error.custom'
            expect(last_response.content_type).to eql 'application/vnd.api+json'
          end
        end
      end

      context 'with a default error formatter that names its media type' do
        let(:declare_errors) { ->(api) { api.default_error_formatter :problem_json } }

        it 'labels an error with that media type' do
          get '/error.custom'
          expect(last_response.content_type).to eql 'application/problem+json'
        end
      end
    end

    context 'with a Markdown content_type' do
      let(:page) do
        Class.new do
          def to_markdown
            "# Hello\n"
          end
        end.new
      end

      markdown_names = %w[md markdown]

      markdown_names.each do |declared|
        context "declared as #{declared}" do
          before do
            markdown_page = page
            subject.content_type :json, 'application/json'
            subject.content_type declared, 'text/markdown; charset=utf-8'
            subject.default_format :json

            subject.get('/page') { markdown_page }
            subject.get('/hash') { { foo: 'bar' } }
            subject.get('/error') { error!('error in markdown', 422) }
            subject.get('/api_format') { env[Grape::Env::API_FORMAT].to_s }
          end

          it 'renders #to_markdown for an Accept: text/markdown header' do
            get '/page', {}, 'HTTP_ACCEPT' => 'text/markdown'
            expect(last_response).to have_attributes(content_type: 'text/markdown; charset=utf-8', body: "# Hello\n")
          end

          markdown_names.each do |extension|
            context "with the #{extension} extension" do
              it 'renders #to_markdown' do
                get "/page.#{extension}"
                expect(last_response).to have_attributes(content_type: 'text/markdown; charset=utf-8', body: "# Hello\n")
              end

              it "negotiates the #{declared} format" do
                get "/api_format.#{extension}"
                expect(last_response.body).to eq declared
              end

              it 'answers in the default format when the body has no Markdown form' do
                get "/hash.#{extension}"
                expect(last_response).to have_attributes(status: 200, content_type: 'application/json', body: '{"foo":"bar"}')
              end

              it 'renders an error as text' do
                get "/error.#{extension}"
                expect(last_response).to have_attributes(status: 422, content_type: 'text/markdown; charset=utf-8', body: 'error in markdown')
              end
            end

            it "renders #to_markdown for ?format=#{extension}" do
              get '/page', format: extension
              expect(last_response).to have_attributes(content_type: 'text/markdown; charset=utf-8', body: "# Hello\n")
            end
          end
        end
      end

      it 'formats the markdown extension with a formatter declared for md' do
        subject.content_type :md, 'text/markdown; charset=utf-8'
        subject.formatter :md, ->(object, _env) { "custom #{object}" }
        subject.get('/page') { 'page' }

        get '/page.markdown'
        expect(last_response.body).to eq 'custom page'
      end

      context 'when none is declared' do
        before do
          subject.content_type :json, 'application/json'
          subject.default_format :json
          subject.get('/page') { 'page' }
        end

        it 'answers the markdown extension in the default format' do
          get '/page.markdown'
          expect(last_response).to have_attributes(content_type: 'application/json', body: '"page"')
        end

        it 'rejects ?format=markdown' do
          get '/page', format: 'markdown'
          expect(last_response.status).to eq 406
        end
      end
    end

    context 'env["api.format"]' do
      before do
        ct = content_type
        subject.post 'attachment' do
          filename = params[:file][:filename]
          content_type ct
          env[Grape::Env::API_FORMAT] = :binary # there's no formatter for :binary, data will be returned "as is"
          header 'Content-Disposition', "attachment; filename*=UTF-8''#{CGI.escape(filename)}"
          params[:file][:tempfile].read
        end
      end

      context 'when image/png' do
        let(:content_type) { 'image/png' }

        %w[/attachment.png attachment].each do |url|
          it "uploads and downloads a PNG file via #{url}" do
            image_filename = 'grape.png'
            post url, file: Rack::Test::UploadedFile.new(image_filename, content_type, true)
            expect(last_response).to have_attributes(status: 201, content_type: eq(content_type), headers: include('Content-Disposition' => "attachment; filename*=UTF-8''grape.png"))
            File.open(image_filename, 'rb') do |io|
              expect(last_response.body).to eq io.read
            end
          end
        end
      end

      context 'when ruby file' do
        let(:content_type) { 'application/x-ruby' }

        it 'uploads and downloads a Ruby file' do
          filename = __FILE__
          post '/attachment.rb', file: Rack::Test::UploadedFile.new(filename, content_type, true)
          expect(last_response).to have_attributes(status: 201, content_type: eq(content_type), headers: include('Content-Disposition' => "attachment; filename*=UTF-8''api_spec.rb"))
          File.open(filename, 'rb') do |io|
            expect(last_response.body).to eq io.read
          end
        end
      end
    end
  end

  context 'custom middleware' do
    let(:phony_middleware) do
      Class.new do
        def initialize(app, *args)
          @args = args
          @app = app
          @block = block_given? || nil
        end

        def call(env)
          env['phony.args'] ||= []
          env['phony.args'] << @args
          env['phony.block'] = true if @block
          @app.call(env)
        end
      end
    end

    let(:message_middleware) do
      Class.new(Grape::Middleware::Base) do
        def call(env)
          env['phony.args'] ||= []
          env['phony.args'] << @options[:message]
          @app.call(env)
        end
      end
    end

    describe '.middleware' do
      it 'includes middleware arguments from settings' do
        subject.use phony_middleware, 'abc', 123
        expect(subject.middleware).to eql [[:use, phony_middleware, 'abc', 123, nil]]
      end

      it 'includes all middleware from stacked settings' do
        subject.use phony_middleware, 123
        subject.use phony_middleware, 'abc'
        subject.use phony_middleware, 'foo'

        expect(subject.middleware).to eql [
          [:use, phony_middleware, 123, nil],
          [:use, phony_middleware, 'abc', nil],
          [:use, phony_middleware, 'foo', nil]
        ]
      end
    end

    describe '.use' do
      it 'adds middleware' do
        subject.use phony_middleware, 123
        expect(subject.middleware).to eql [[:use, phony_middleware, 123, nil]]
      end

      it 'does not show up outside the namespace' do
        example = self
        inner_middleware = nil
        subject.use phony_middleware, 123
        subject.namespace :awesome do
          use example.phony_middleware, 'abc'
          inner_middleware = middleware
        end

        expect(subject.middleware).to eql [[:use, phony_middleware, 123, nil]]
        expect(inner_middleware).to eql [[:use, phony_middleware, 123, nil], [:use, phony_middleware, 'abc', nil]]
      end

      it 'calls the middleware' do
        subject.use phony_middleware, 'hello'
        subject.get '/' do
          env['phony.args'].first.first
        end

        get '/'
        expect(last_response.body).to eql 'hello'
      end

      # A route goes through every middleware of its scope, wherever it is
      # declared in it (#1331), and warns about the ones below it until 5.0.
      context 'when declared below a route' do
        let(:warning) { %r{\AGrape: since 4\.2\.0, GET / also goes through what is declared below it in the same scope: `use #<Class:0x\h+>`} }

        it 'applies to that route' do
          subject.get('/') { env['phony.args'].inspect }
          subject.use phony_middleware, 'below'

          expect { get '/' }.to output(warning).to_stderr
          expect(last_response.body).to eql [['below']].inspect
        end

        it 'applies to that route after the middleware declared above it' do
          subject.use phony_middleware, 'above'
          subject.get('/') { env['phony.args'].flatten.inspect }
          subject.use phony_middleware, 'below'

          expect { get '/' }.to output(warning).to_stderr
          expect(last_response.body).to eql %w[above below].inspect
        end
      end

      # Regression: a Proc passed as the last argument was taken for the block,
      # so a middleware configured with a callable was built without it.
      context 'when the last argument is a Proc' do
        let(:callable_middleware) do
          Class.new do
            def initialize(app, callable, &block)
              @app = app
              @callable = callable
              @block = block
            end

            def call(env)
              env['callable_middleware'] = [@callable.call, @block&.call].compact.join(' and ')
              @app.call(env)
            end
          end
        end

        it 'hands the Proc to the middleware as an argument' do
          subject.use callable_middleware, -> { 'argument' }
          subject.get('/') { env['callable_middleware'] }

          get '/'
          expect(last_response.body).to eq('argument')
        end

        it 'hands the middleware a block given alongside it' do
          subject.use(callable_middleware, -> { 'argument' }) { 'block' }
          subject.get('/') { env['callable_middleware'] }

          get '/'
          expect(last_response.body).to eq('argument and block')
        end

        it 'hands the Proc to a middleware inserted before another as an argument' do
          subject.use phony_middleware
          subject.insert_before phony_middleware, callable_middleware, -> { 'argument' }
          subject.get('/') { env['callable_middleware'] }

          get '/'
          expect(last_response.body).to eq('argument')
        end
      end
    end

    describe '.rescue_from declared below a route' do
      let(:boom) { Class.new(StandardError) }
      let(:warning) { %r{\AGrape: since 4\.2\.0, GET / also goes through what is declared below it in the same scope: `rescue_from`} }

      it 'applies to that route' do
        error_class = boom
        subject.get('/') { raise error_class }
        subject.rescue_from(error_class) { error!('below', 480) }

        expect { get '/' }.to output(warning).to_stderr
        expect(last_response.status).to eq(480)
      end

      it 'applies to that route along with the rescue_from declared above it' do
        error_class = boom
        subject.rescue_from(ArgumentError) { error!('above', 481) }
        subject.get('/') { raise(params[:above] ? ArgumentError : error_class) }
        subject.rescue_from(error_class) { error!('below', 480) }

        expect { get '/' }.to output(warning).to_stderr
        expect(last_response.status).to eq(480)
        get '/', above: true
        expect(last_response.status).to eq(481)
      end

      it 'adds a block if one is given' do
        block = -> {}
        subject.use phony_middleware, &block
        expect(subject.middleware).to eql [[:use, phony_middleware, block]]
      end

      it 'uses a block if one is given' do
        block = -> {}
        subject.use phony_middleware, &block
        subject.get '/' do
          env['phony.block'].inspect
        end

        get '/'
        expect(last_response.body).to eq('true')
      end

      it 'does not destroy the middleware settings on multiple runs' do
        block = -> {}
        subject.use phony_middleware, &block
        subject.get '/' do
          env['phony.block'].inspect
        end

        2.times do
          get '/'
          expect(last_response.body).to eq('true')
        end
      end

      it 'mounts behind error middleware' do
        m = Class.new(Grape::Middleware::Base) do
          def before
            throw :error, message: 'Caught in the Net', status: 400
          end
        end
        subject.use m
        subject.get '/'
        get '/'
        expect(last_response).to have_attributes(status: 400, body: 'Caught in the Net')
      end

      context 'when middleware initialize as keywords' do
        let(:middleware_with_keywords) do
          Class.new do
            def initialize(app, keyword:)
              @app = app
              @keyword = keyword
            end

            def call(env)
              env['middleware_with_keywords'] = @keyword
              @app.call(env)
            end
          end
        end

        before do
          subject.use middleware_with_keywords, keyword: 'hello'
          subject.get '/' do
            env['middleware_with_keywords']
          end
          get '/'
        end

        it 'returns the middleware value' do
          expect(last_response.body).to eq('hello')
        end
      end
    end

    # Until 5.0, a route warns about the middleware declared below it (#1331).
    def warning_below_route(declared)
      "Grape: since 4.2.0, GET / also goes through what is declared below it in the same scope: `#{declared}` " \
        "(see UPGRADING.md). Declare those above the route, or in a namespace holding only the routes they should cover.\n"
    end

    describe '.insert_before' do
      it 'runs before a given middleware' do
        subject.use phony_middleware, 'hello'
        subject.insert_before phony_middleware, message_middleware, message: 'bye'
        subject.get '/' do
          env['phony.args'].join(' ')
        end

        get '/'
        expect(last_response.body).to eql 'bye hello'
      end

      it 'runs before a given middleware for a route declared above it' do
        subject.use phony_middleware, 'hello'
        subject.get('/') { env['phony.args'].join(' ') }
        subject.insert_before phony_middleware, message_middleware, message: 'bye'

        expect { get '/' }.to output(warning_below_route('insert_before')).to_stderr
        expect(last_response.body).to eql 'bye hello'
      end
    end

    describe '.insert_after' do
      it 'runs after a given middleware' do
        subject.use phony_middleware, 'hello'
        subject.insert_after phony_middleware, message_middleware, message: 'bye'
        subject.get '/' do
          env['phony.args'].join(' ')
        end

        get '/'
        expect(last_response.body).to eql 'hello bye'
      end

      it 'runs after a given middleware for a route declared above it' do
        subject.use phony_middleware, 'hello'
        subject.get('/') { env['phony.args'].join(' ') }
        subject.insert_after phony_middleware, message_middleware, message: 'bye'

        expect { get '/' }.to output(warning_below_route('insert_after')).to_stderr
        expect(last_response.body).to eql 'hello bye'
      end
    end

    describe '.insert' do
      it 'inserts middleware in a specific location in the stack' do
        subject.use phony_middleware, 'bye'
        subject.insert 0, message_middleware, message: 'good'
        subject.insert 0, message_middleware, message: 'hello'
        subject.get '/' do
          env['phony.args'].join(' ')
        end

        get '/'
        expect(last_response.body).to eql 'hello good bye'
      end

      it 'inserts middleware for a route declared above it' do
        subject.use phony_middleware, 'bye'
        subject.get('/') { env['phony.args'].join(' ') }
        subject.insert 0, message_middleware, message: 'hello'

        expect { get '/' }.to output(warning_below_route('insert')).to_stderr
        expect(last_response.body).to eql 'hello bye'
      end
    end
  end

  describe '.http_basic' do
    it 'protects any resources on the same scope' do
      subject.http_basic do |u, _p|
        u == 'allow'
      end
      subject.get(:hello) { 'Hello, world.' }
      get '/hello'
      expect(last_response).to be_unauthorized
      get '/hello', {}, 'HTTP_AUTHORIZATION' => encode_basic_auth('allow', 'whatever')
      expect(last_response).to be_successful
    end

    it 'is scopable' do
      subject.get(:hello) { 'Hello, world.' }
      subject.namespace :admin do
        http_basic do |u, _p|
          u == 'allow'
        end

        get(:hello) { 'Hello, world.' }
      end

      get '/hello'
      expect(last_response).to be_successful
      get '/admin/hello'
      expect(last_response).to be_unauthorized
    end

    # #1331: only the route declared directly in the scope warns, as one in a
    # namespace was already protected.
    it 'protects the routes declared above it in its scope' do
      subject.get(:hello) { 'Hello, world.' }
      subject.namespace(:admin) { get(:hello) { 'Hello, admin.' } }
      subject.http_basic { |u, _p| u == 'allow' }

      expect { get '/hello' }.to output(
        'Grape: since 4.2.0, GET /hello also goes through what is declared below it in the same scope: `auth :http_basic` ' \
        "(see UPGRADING.md). Declare those above the route, or in a namespace holding only the routes they should cover.\n"
      ).to_stderr
      expect(last_response).to be_unauthorized
      get '/admin/hello'
      expect(last_response).to be_unauthorized
      get '/hello', {}, 'HTTP_AUTHORIZATION' => encode_basic_auth('allow', 'whatever')
      expect(last_response).to be_successful
    end

    it 'leaves the routes of a sibling namespace alone' do
      subject.namespace(:public) { get(:hello) { 'Hello, world.' } }
      subject.namespace(:admin) do
        get(:hello) { 'Hello, admin.' }
        http_basic { |u, _p| u == 'allow' }
      end

      expect { get '/public/hello' }.to output(%r{\AGrape: since 4\.2\.0, GET /admin/hello also goes through}).to_stderr
      expect(last_response).to be_successful
      get '/admin/hello'
      expect(last_response).to be_unauthorized
    end

    it 'is callable via .auth as well' do
      subject.auth :http_basic do |u, _p|
        u == 'allow'
      end

      subject.get(:hello) { 'Hello, world.' }
      get '/hello'
      expect(last_response).to be_unauthorized
      get '/hello', {}, 'HTTP_AUTHORIZATION' => encode_basic_auth('allow', 'whatever')
      expect(last_response).to be_successful
    end

    it 'has access to the current endpoint' do
      basic_auth_context = nil

      subject.http_basic do |u, _p|
        basic_auth_context = self

        u == 'allow'
      end

      subject.get(:hello) { 'Hello, world.' }
      get '/hello', {}, 'HTTP_AUTHORIZATION' => encode_basic_auth('allow', 'whatever')
      expect(basic_auth_context).to be_a(Grape::Endpoint)
    end

    it 'has access to helper methods' do
      subject.helpers do
        def authorize?(user, password)
          user == 'allow' && password == 'whatever'
        end
      end

      subject.http_basic do |u, p|
        authorize?(u, p)
      end

      subject.get(:hello) { 'Hello, world.' }
      get '/hello', {}, 'HTTP_AUTHORIZATION' => encode_basic_auth('allow', 'whatever')
      expect(last_response).to be_successful
      get '/hello', {}, 'HTTP_AUTHORIZATION' => encode_basic_auth('disallow', 'whatever')
      expect(last_response).to be_unauthorized
    end

    context 'when the authenticator sets an instance variable' do
      subject do
        Class.new(described_class) do
          http_basic do |u, _p|
            @hello = 'Hello, world.'

            u == 'allow'
          end

          get(:hello) { @hello }
        end
      end

      it 'is accessible to routes' do
        get '/hello', {}, 'HTTP_AUTHORIZATION' => encode_basic_auth('allow', 'whatever')
        expect(last_response).to have_attributes(status: 200, body: 'Hello, world.')
      end
    end
  end

  describe '.logger' do
    it 'returns an instance of Logger class by default' do
      expect(subject.logger.class).to eql Logger
    end

    context 'with a custom logger' do
      subject do
        Class.new(described_class) do
          def self.io
            @io ||= StringIO.new
          end
          logger Logger.new(io)
        end
      end

      it 'exposes its interaface' do
        message = 'this will be logged'
        subject.logger.info message
        expect(subject.io.string).to include(message)
      end

      it 'is not replaced by a logger another API sets' do
        other_logger = Logger.new(StringIO.new)
        api = subject
        Class.new(described_class) { logger other_logger }
        api.logger.info 'still mine'
        expect(api.io.string).to include('still mine')
      end

      it 'is inherited by a subclass' do
        Class.new(subject).logger.info 'from the subclass'
        expect(subject.io.string).to include('from the subclass')
      end
    end

    context 'with a level set on the default logger' do
      let(:app) do
        mounted = Class.new(described_class) do
          format :txt
          logger.level = Logger::WARN
          get('/') { logger.level.to_s }
        end
        Class.new(described_class) { mount mounted }
      end

      it 'applies to the endpoints of the API once mounted' do
        get '/'
        expect(last_response.body).to eq(Logger::WARN.to_s)
      end
    end
  end

  describe '.helpers' do
    it 'is accessible from the endpoint' do
      subject.helpers do
        def hello
          'Hello, world.'
        end
      end

      subject.get '/howdy' do
        hello
      end

      get '/howdy'
      expect(last_response.body).to eql 'Hello, world.'
    end

    it 'includes all known helpers in scope when called with no args and no block' do
      subject.helpers do
        def hello
          'Hello, world.'
        end
      end

      new_mod = subject.helpers
      expect(new_mod.instance_methods).to include(:hello)
    end

    it 'is scopable' do
      subject.helpers do
        def generic
          'always there'
        end
      end

      subject.namespace :admin do
        helpers do
          def secret
            'only in admin'
          end
        end

        get '/secret' do
          [generic, secret].join ':'
        end
      end

      subject.get '/generic' do
        [generic, respond_to?(:secret)].join ':'
      end

      get '/generic'
      expect(last_response.body).to eql 'always there:false'
      get '/admin/secret'
      expect(last_response.body).to eql 'always there:only in admin'
    end

    it 'is reopenable' do
      subject.helpers do
        def one
          1
        end
      end

      subject.helpers do
        def two
          2
        end
      end

      subject.get 'howdy' do
        [one, two]
      end

      expect { get '/howdy' }.not_to raise_error
    end

    it 'allows for modules' do
      mod = Module.new do
        def hello
          'Hello, world.'
        end
      end
      subject.helpers mod

      subject.get '/howdy' do
        hello
      end

      get '/howdy'
      expect(last_response.body).to eql 'Hello, world.'
    end

    it 'allows multiple calls with modules and blocks' do
      subject.helpers Module.new do
        def one
          1
        end
      end
      subject.helpers Module.new do
        def two
          2
        end
      end
      subject.helpers do
        def three
          3
        end
      end
      subject.get 'howdy' do
        [one, two, three]
      end
      expect { get '/howdy' }.not_to raise_error
    end

    context 'when declared after a route of the same scope' do
      it 'is accessible from that route' do
        subject.get '/howdy' do
          hello
        end

        subject.helpers do
          def hello
            'Hello, world.'
          end
        end

        get '/howdy'
        expect(last_response.body).to eql 'Hello, world.'
      end

      it 'is accessible from that route in a namespace' do
        subject.namespace :foo do
          get :howdy do
            hello
          end

          helpers do
            def hello
              'Hello, world.'
            end
          end
        end

        get '/foo/howdy'
        expect(last_response.body).to eql 'Hello, world.'
      end
    end

    it 'answers every route of its scope with the last definition of a helper' do
      subject.helpers do
        def greeting
          'first'
        end
      end

      subject.get '/before' do
        greeting
      end

      subject.helpers do
        def greeting
          'second'
        end
      end

      subject.get '/after' do
        greeting
      end

      expect { get '/before' }.to output(
        'Grape: helper `greeting` is defined again below GET /before in the same scope, so since 4.2.0 ' \
        "that route answers with the later definition (see UPGRADING.md). Rename one of them, or declare the route in its own namespace.\n"
      ).to_stderr
      expect(last_response.body).to eql 'second'
      get '/after'
      expect(last_response.body).to eql 'second'
    end

    it 'does not warn for a helper declared below a route that only adds methods' do
      subject.helpers do
        def greeting
          'Hello'
        end
      end

      subject.get '/howdy' do
        [greeting, audience].join(', ')
      end

      subject.helpers do
        def audience
          'world.'
        end
      end

      expect { get '/howdy' }.not_to output.to_stderr
      expect(last_response.body).to eql 'Hello, world.'
    end

    it 'does not warn for a helper redefined in an enclosing scope, which already reached the route' do
      subject.helpers do
        def greeting
          'first'
        end
      end

      subject.namespace :nested do
        get '/howdy' do
          greeting
        end
      end

      subject.helpers do
        def greeting
          'second'
        end
      end

      expect { get '/nested/howdy' }.not_to output.to_stderr
      expect(last_response.body).to eql 'second'
    end
  end

  describe '.scope' do
    # TODO: refactor this to not be tied to versioning. How about a generic
    # .setting macro?
    it 'scopes the various settings' do
      subject.prefix 'new'

      subject.scope :legacy do
        prefix 'legacy'
        get '/abc' do
          'abc'
        end
      end

      subject.get '/def' do
        'def'
      end

      get '/new/abc'
      expect(last_response).to be_not_found
      get '/legacy/abc'
      expect(last_response).to be_successful
      get '/legacy/def'
      expect(last_response).to be_not_found
      get '/new/def'
      expect(last_response).to be_successful
    end
  end

  describe 'lifecycle' do
    let!(:lifecycle) { [] }
    let!(:standard_cycle) do
      %i[before before_validation after_validation api_call after finally]
    end

    let!(:validation_error) do
      %i[before before_validation finally]
    end

    let!(:errored_cycle) do
      %i[before before_validation after_validation api_call finally]
    end

    before do
      current_cycle = lifecycle

      subject.before do
        current_cycle << :before
      end

      subject.before_validation do
        current_cycle << :before_validation
      end

      subject.after_validation do
        current_cycle << :after_validation
      end

      subject.after do
        current_cycle << :after
      end

      subject.finally do
        current_cycle << :finally
      end
    end

    context 'when the api_call succeeds' do
      before do
        current_cycle = lifecycle

        subject.get 'api_call' do
          current_cycle << :api_call
        end
      end

      it 'follows the standard life_cycle' do
        get '/api_call'
        expect(lifecycle).to eq standard_cycle
      end
    end

    context 'when the api_call has a controlled error' do
      before do
        current_cycle = lifecycle

        subject.get 'api_call' do
          current_cycle << :api_call
          error!(:some_error)
        end
      end

      it 'follows the errored life_cycle (skips after)' do
        get '/api_call'
        expect(lifecycle).to eq errored_cycle
      end
    end

    context 'when the api_call has an exception' do
      before do
        current_cycle = lifecycle

        subject.get 'api_call' do
          current_cycle << :api_call
          raise StandardError
        end
      end

      it 'follows the errored life_cycle (skips after)' do
        expect { get '/api_call' }.to raise_error(StandardError)
        expect(lifecycle).to eq errored_cycle
      end
    end

    context 'when the api_call fails validation' do
      before do
        current_cycle = lifecycle

        subject.params do
          requires :some_param, type: String
        end

        subject.get 'api_call' do
          current_cycle << :api_call
        end
      end

      it 'follows the failed_validation cycle (skips after_validation, api_call & after)' do
        get '/api_call'
        expect(lifecycle).to eq validation_error
      end
    end
  end

  describe '.finally' do
    let!(:code) { { has_executed: false } }
    let(:block_to_run) do
      code_to_execute = code
      proc do
        code_to_execute[:has_executed] = true
      end
    end

    context 'when the ensure block has no exceptions' do
      before { subject.finally(&block_to_run) }

      context 'when no API call is made' do
        it 'has not executed the ensure code' do
          expect(code[:has_executed]).to be false
        end
      end

      context 'when no errors occurs' do
        before do
          subject.get '/no_exceptions' do
            'success'
          end
        end

        it 'executes the ensure code' do
          get '/no_exceptions'
          expect(last_response.body).to eq 'success'
          expect(code[:has_executed]).to be true
        end

        context 'with a helper' do
          let(:block_to_run) do
            code_to_execute = code
            proc do
              code_to_execute[:value] = some_helper
            end
          end

          before do
            subject.helpers do
              def some_helper
                'some_value'
              end
            end

            subject.get '/with_helpers' do
              'success'
            end
          end

          it 'has access to the helper' do
            get '/with_helpers'
            expect(code[:value]).to eq 'some_value'
          end
        end
      end

      context 'when an unhandled occurs inside the API call' do
        before do
          subject.get '/unhandled_exception' do
            raise StandardError
          end
        end

        it 'executes the ensure code' do
          expect { get '/unhandled_exception' }.to raise_error StandardError
          expect(code[:has_executed]).to be true
        end
      end

      context 'when a handled error occurs inside the API call' do
        before do
          subject.rescue_from(StandardError) { error! 'handled' }
          subject.get '/handled_exception' do
            raise StandardError
          end
        end

        it 'executes the ensure code' do
          get '/handled_exception'
          expect(code[:has_executed]).to be true
          expect(last_response.body).to eq 'handled'
        end
      end
    end
  end

  describe '.rescue_from' do
    it 'does not rescue errors when rescue_from is not set' do
      subject.get '/exception' do
        raise 'rain!'
      end
      expect { get '/exception' }.to raise_error(RuntimeError, 'rain!')
    end

    it 'uses custom helpers defined by using #helpers method' do
      subject.helpers do
        def custom_error!(name)
          error! "hello #{name}"
        end
      end
      subject.rescue_from(ArgumentError) { custom_error! :bob }
      subject.get '/custom_error' do
        raise ArgumentError
      end
      get '/custom_error'
      expect(last_response.body).to eq 'hello bob'
    end

    context 'with multiple apis' do
      let(:a) do
        Class.new(described_class) do
          namespace :a do
            helpers do
              def foo
                error!('foo', 401)
              end
            end

            rescue_from(:all) { foo }

            get { raise 'boo' }
          end
        end
      end
      let(:b) do
        Class.new(described_class) do
          namespace :b do
            helpers do
              def foo
                error!('bar', 401)
              end
            end

            rescue_from(:all) { foo }

            get { raise 'boo' }
          end
        end
      end

      before do
        subject.mount a
        subject.mount b
      end

      it 'avoids polluting global namespace' do
        get '/a'
        expect(last_response.body).to eq('foo')
        get '/b'
        expect(last_response.body).to eq('bar')
        get '/a'
        expect(last_response.body).to eq('foo')
      end
    end

    it 'rescues all errors if rescue_from :all is called' do
      subject.rescue_from :all
      subject.get '/exception' do
        raise 'rain!'
      end
      get '/exception'
      expect(last_response).to have_attributes(status: 500, body: 'rain!')
    end

    it 'rescues all errors with a json formatter' do
      subject.format :json
      subject.default_format :json
      subject.rescue_from :all
      subject.get '/exception' do
        raise 'rain!'
      end
      get '/exception'
      expect(last_response).to have_attributes(status: 500, parse_json_body: { 'error' => 'rain!' })
    end

    it 'rescues only certain errors if rescue_from is called with specific errors' do
      subject.rescue_from ArgumentError
      subject.get('/rescued') { raise ArgumentError }
      subject.get('/unrescued') { raise 'beefcake' }

      get '/rescued'
      expect(last_response).to be_server_error

      expect { get '/unrescued' }.to raise_error(RuntimeError, 'beefcake')
    end

    it 'mimics default ruby "rescue" handler' do
      # The exception is matched to the rescue starting at the top, and matches only once

      subject.rescue_from ArgumentError do |e|
        error!(e, 402)
      end
      subject.rescue_from StandardError do |e|
        error!(e, 401)
      end

      subject.get('/child_of_standard_error') { raise ArgumentError }
      subject.get('/standard_error') { raise StandardError }

      get '/child_of_standard_error'
      expect(last_response.status).to be 402

      get '/standard_error'
      expect(last_response).to be_unauthorized
    end

    context 'CustomError subclass of Grape::Exceptions::Base' do
      before do
        stub_const('ApiSpec::CustomError', Class.new(Grape::Exceptions::Base))
      end

      it 'does not re-raise exceptions of type Grape::Exceptions::Base' do
        subject.get('/custom_exception') { raise ApiSpec::CustomError }

        expect { get '/custom_exception' }.not_to raise_error
      end

      it 'rescues custom grape exceptions' do
        subject.rescue_from ApiSpec::CustomError do |e|
          error!('New Error', e.status)
        end
        subject.get '/custom_error' do
          raise ApiSpec::CustomError.new(status: 400, message: 'Custom Error')
        end

        get '/custom_error'
        expect(last_response).to have_attributes(status: 400, body: 'New Error')
      end
    end

    it 'can rescue exceptions raised in the formatter' do
      formatter = instance_double(Proc)
      allow(formatter).to receive(:call) { raise StandardError }
      allow(Grape::Formatter).to receive(:formatter_for) { formatter }

      subject.rescue_from :all do |_e|
        error!('Formatter Error', 500)
      end
      subject.get('/formatter_exception') { 'Hello world' }

      expect { get '/formatter_exception' }.to output(/caught error of type StandardError in after callback/).to_stderr
      expect(last_response).to have_attributes(status: 500, body: 'Formatter Error')
    end

    context 'when rescue_from block returns an invalid response' do
      it 'returns a formatted response' do
        subject.rescue_from(:all) { 'error' }
        subject.get('/') { raise }
        get '/'
        expect(last_response).to have_attributes(status: 500, body: 'Invalid response')
      end
    end
  end

  describe '.rescue_from klass, block' do
    it 'rescues Exception' do
      subject.rescue_from RuntimeError do |e|
        error!("rescued from #{e.message}", 202)
      end
      subject.get '/exception' do
        raise 'rain!'
      end
      get '/exception'
      expect(last_response).to have_attributes(status: 202, body: 'rescued from rain!')
    end

    context 'custom errors' do
      before do
        stub_const('ConnectionError', Class.new(RuntimeError))
        stub_const('DatabaseError', Class.new(RuntimeError))
        stub_const('CommunicationError', Class.new(StandardError))
      end

      it 'rescues an error via rescue_from :all' do
        subject.rescue_from :all do |e|
          error!("rescued from #{e.class.name}", 500)
        end
        subject.get '/exception' do
          raise ConnectionError
        end
        get '/exception'
        expect(last_response).to have_attributes(status: 500, body: 'rescued from ConnectionError')
      end

      it 'rescues a specific error' do
        subject.rescue_from ConnectionError do |e|
          error!("rescued from #{e.class.name}", 500)
        end
        subject.get '/exception' do
          raise ConnectionError
        end
        get '/exception'
        expect(last_response).to have_attributes(status: 500, body: 'rescued from ConnectionError')
      end

      it 'rescues a subclass of an error by default' do
        subject.rescue_from RuntimeError do |e|
          error!("rescued from #{e.class.name}", 500)
        end
        subject.get '/exception' do
          raise ConnectionError
        end
        get '/exception'
        expect(last_response).to have_attributes(status: 500, body: 'rescued from ConnectionError')
      end

      it 'rescues multiple specific errors' do
        subject.rescue_from ConnectionError do |e|
          error!("rescued from #{e.class.name}", 500)
        end
        subject.rescue_from DatabaseError do |e|
          error!("rescued from #{e.class.name}", 500)
        end
        subject.get '/connection' do
          raise ConnectionError
        end
        subject.get '/database' do
          raise DatabaseError
        end
        get '/connection'
        expect(last_response).to have_attributes(status: 500, body: 'rescued from ConnectionError')
        get '/database'
        expect(last_response).to have_attributes(status: 500, body: 'rescued from DatabaseError')
      end

      it 'does not rescue a different error' do
        subject.rescue_from RuntimeError do |e|
          error!("rescued from #{e.class.name}", 500)
        end
        subject.get '/uncaught' do
          raise CommunicationError
        end
        expect { get '/uncaught' }.to raise_error(CommunicationError)
      end
    end
  end

  describe '.rescue_from klass, lambda' do
    it 'rescues an error with the lambda' do
      subject.rescue_from ArgumentError, lambda {
        error!('rescued with a lambda', 400)
      }
      subject.get('/rescue_lambda') { raise ArgumentError }

      get '/rescue_lambda'
      expect(last_response).to have_attributes(status: 400, body: 'rescued with a lambda')
    end

    it 'can execute the lambda with an argument' do
      subject.rescue_from ArgumentError, lambda { |e|
        error!(e.message, 400)
      }
      subject.get('/rescue_lambda') { raise ArgumentError, 'lambda takes an argument' }

      get '/rescue_lambda'
      expect(last_response).to have_attributes(status: 400, body: 'lambda takes an argument')
    end
  end

  describe '.rescue_from klass, with: :method_name' do
    it 'rescues an error with the specified method name' do
      subject.helpers do
        def rescue_arg_error
          error!('500 ArgumentError', 500)
        end

        def rescue_no_method_error
          error!('500 NoMethodError', 500)
        end
      end
      subject.rescue_from ArgumentError, with: :rescue_arg_error
      subject.rescue_from NoMethodError, with: :rescue_no_method_error
      subject.get('/rescue_arg_error') { raise ArgumentError }
      subject.get('/rescue_no_method_error') { raise NoMethodError }

      get '/rescue_arg_error'
      expect(last_response).to have_attributes(status: 500, body: '500 ArgumentError')

      get '/rescue_no_method_error'
      expect(last_response).to have_attributes(status: 500, body: '500 NoMethodError')
    end

    it 'aborts if the specified method name does not exist' do
      subject.rescue_from :all, with: :not_exist_method
      subject.get('/rescue_method') { raise StandardError }

      expect { get '/rescue_method' }.to raise_error(NameError, /^undefined method [`']not_exist_method'/)
    end

    it 'correctly chooses exception handler if :all handler is specified' do
      subject.helpers do
        def rescue_arg_error
          error!('500 ArgumentError', 500)
        end

        def rescue_all_errors
          error!('500 AnotherError', 500)
        end
      end

      subject.rescue_from ArgumentError, with: :rescue_arg_error
      subject.rescue_from :all, with: :rescue_all_errors
      subject.get('/argument_error') { raise ArgumentError }
      subject.get('/another_error') { raise NoMethodError }

      get '/argument_error'
      expect(last_response).to have_attributes(status: 500, body: '500 ArgumentError')

      get '/another_error'
      expect(last_response).to have_attributes(status: 500, body: '500 AnotherError')
    end
  end

  describe '.rescue_from klass, rescue_subclasses: boolean' do
    before do
      parent_error = Class.new(StandardError)
      stub_const('ApiSpec::APIErrors::ParentError', parent_error)
      stub_const('ApiSpec::APIErrors::ChildError', Class.new(parent_error))
    end

    it 'rescues error as well as subclass errors with rescue_subclasses option set' do
      subject.rescue_from ApiSpec::APIErrors::ParentError, rescue_subclasses: true do |e|
        error!("rescued from #{e.class.name}", 500)
      end
      subject.get '/caught_child' do
        raise ApiSpec::APIErrors::ChildError
      end
      subject.get '/caught_parent' do
        raise ApiSpec::APIErrors::ParentError
      end
      subject.get '/uncaught_parent' do
        raise StandardError
      end

      get '/caught_child'
      expect(last_response).to be_server_error
      get '/caught_parent'
      expect(last_response).to be_server_error
      expect { get '/uncaught_parent' }.to raise_error(StandardError)
    end

    it 'sets rescue_subclasses to true by default' do
      subject.rescue_from ApiSpec::APIErrors::ParentError do |e|
        error!("rescued from #{e.class.name}", 500)
      end
      subject.get '/caught_child' do
        raise ApiSpec::APIErrors::ChildError
      end

      get '/caught_child'
      expect(last_response).to be_server_error
    end

    it 'rescues the exact error class if rescue_subclasses is false' do
      subject.rescue_from ApiSpec::APIErrors::ParentError, rescue_subclasses: false do |e|
        error!("rescued from #{e.class.name}", 500)
      end
      subject.get '/caught_parent' do
        raise ApiSpec::APIErrors::ParentError
      end

      get '/caught_parent'
      expect(last_response).to have_attributes(status: 500, body: 'rescued from ApiSpec::APIErrors::ParentError')
    end

    it 'does not rescue child errors if rescue_subclasses is false' do
      subject.rescue_from ApiSpec::APIErrors::ParentError, rescue_subclasses: false do |e|
        error!("rescued from #{e.class.name}", 500)
      end
      subject.get '/uncaught' do
        raise ApiSpec::APIErrors::ChildError
      end
      expect { get '/uncaught' }.to raise_error(ApiSpec::APIErrors::ChildError)
    end
  end

  describe '.rescue_from :grape_exceptions' do
    before do
      subject.rescue_from :grape_exceptions
    end

    let(:grape_exception) do
      Grape::Exceptions::Base.new(status: 400, message: 'Grape Error')
    end

    it 'rescues grape exceptions' do
      exception = grape_exception
      subject.get('/grape_exception') { raise exception }

      get '/grape_exception'

      expect(last_response).to have_attributes(status: eq(exception.status), body: eq(exception.message))
    end

    it 'rescues grape exceptions with a user-defined handler' do
      subject.rescue_from grape_exception.class do |_error|
        error!('Redefined Error', 403)
      end

      exception = grape_exception
      subject.get('/grape_exception') { raise exception }

      get '/grape_exception'

      expect(last_response).to have_attributes(status: 403, body: 'Redefined Error')
    end

    # The opt-in exists to keep Grape's own errors rendering with their own
    # status. A catch-all registered as a class is matched before it, and
    # Grape's exceptions are StandardErrors, so it used to be silently inert
    # unless the catch-all happened to be spelled `rescue_from :all`.
    context 'with a catch-all class handler' do
      # Not the subject: the bare `rescue_from :grape_exceptions` the describe
      # registers on that would reach these routes too.
      let(:app) do
        Class.new(Grape::API) do
          format :json
          rescue_from(StandardError) { error!({ h: 'catch-all' }, 500) }
          rescue_from(:grape_exceptions) { |e| error!({ h: 'grape' }, e.status) }
          params { requires :n, type: Integer }
          get('/validated') { 'ok' }
          get('/boom') { raise ArgumentError, 'app error' }
        end
      end

      it 'keeps a validation failure a 400' do
        get '/validated'

        expect(last_response).to have_attributes(status: 400, parse_json_body: { 'h' => 'grape' })
      end

      it 'still sends the application’s own errors to the catch-all' do
        get '/boom'

        expect(last_response).to have_attributes(status: 500, parse_json_body: { 'h' => 'catch-all' })
      end
    end

    it 'lets a handler registered for a grape exception class win over the opt-in' do
      subject.rescue_from(Grape::Exceptions::ValidationErrors) { error!('specific', 422) }
      subject.rescue_from(StandardError) { error!('catch-all', 500) }
      subject.params { requires :n, type: Integer }
      subject.get('/validated') { 'ok' }

      get '/validated'

      expect(last_response).to have_attributes(status: 422, body: 'specific')
    end

    it 'does not intercept an exception that is not a grape exception' do
      subject.rescue_from(StandardError) { error!('catch-all', 500) }
      subject.get('/boom') { raise ArgumentError }

      get '/boom'

      expect(last_response).to have_attributes(status: 500, body: 'catch-all')
    end
  end

  describe '.error_format' do
    it 'rescues all errors and return :txt' do
      subject.rescue_from :all
      subject.format :txt
      subject.get '/exception' do
        raise 'rain!'
      end
      get '/exception'
      expect(last_response.body).to eql 'rain!'
    end

    it 'rescues all errors and return :txt with backtrace' do
      subject.rescue_from :all, backtrace: true
      subject.format :txt
      subject.get '/exception' do
        raise 'rain!'
      end
      get '/exception'
      expect(last_response.body.start_with?("rain!\r\n")).to be true
    end

    it 'rescues all errors with a default formatter' do
      subject.default_format :foo
      subject.content_type :foo, 'text/foo'
      subject.rescue_from :all
      subject.get '/exception' do
        raise 'rain!'
      end
      get '/exception.foo'
      expect(last_response.body).to start_with 'rain!'
    end

    it 'defaults the error formatter to format' do
      subject.format :json
      subject.rescue_from :all
      subject.content_type :json, 'application/json'
      subject.content_type :foo, 'text/foo'
      subject.get '/exception' do
        raise 'rain!'
      end
      get '/exception.json'
      expect(last_response.body).to eq('{"error":"rain!"}')
      get '/exception.foo'
      expect(last_response.body).to eq('{"error":"rain!"}')
    end

    context 'class' do
      let(:custom_error_formatter) do
        Class.new do
          def self.call(error:, **)
            "message: #{error.message} @backtrace"
          end
        end
      end

      it 'returns a custom error format' do
        subject.rescue_from :all, backtrace: true
        subject.error_formatter :txt, custom_error_formatter
        subject.get('/exception') { raise 'rain!' }

        get '/exception'
        expect(last_response.body).to eq('message: rain! @backtrace')
      end

      it 'returns a custom error format (using keyword :with)' do
        subject.rescue_from :all, backtrace: true
        subject.error_formatter :txt, with: custom_error_formatter
        subject.get('/exception') { raise 'rain!' }

        get '/exception'
        expect(last_response.body).to eq('message: rain! @backtrace')
      end

      it 'returns a modified error with a custom error format' do
        subject.rescue_from :all, backtrace: true do |e|
          error!('raining dogs and cats', 418, {}, e.backtrace, e)
        end
        subject.error_formatter :txt, with: custom_error_formatter
        subject.get '/exception' do
          raise 'rain!'
        end
        get '/exception'
        expect(last_response.body).to eq('message: raining dogs and cats @backtrace')
      end
    end

    context 'with status and headers exposed (issue 2527)' do
      it 'passes the HTTP status and headers into a custom error formatter' do
        subject.format :txt
        subject.error_formatter :txt, ->(error:, **) { "[#{error.status}] #{error.message} (#{error.headers['x-marker']})" }
        subject.rescue_from :all do
          error!('boom', 418, 'x-marker' => 'hit')
        end
        subject.get('/exception') { raise 'rain!' }

        get '/exception'
        expect(last_response).to have_attributes(status: 418, body: '[418] boom (hit)')
      end
    end

    it 'rescues all errors and return :json' do
      subject.rescue_from :all
      subject.format :json
      subject.get '/exception' do
        raise 'rain!'
      end
      get '/exception'
      expect(last_response.body).to eql '{"error":"rain!"}'
    end

    it 'rescues all errors and return :json with backtrace' do
      subject.rescue_from :all, backtrace: true
      subject.format :json
      subject.get '/exception' do
        raise 'rain!'
      end
      get '/exception'
      json = last_response.parse_json_body
      expect(json['error']).to eql 'rain!'
      expect(json['backtrace'].length).to be > 0
    end

    it 'rescues error! and return txt' do
      subject.format :txt
      subject.get '/error' do
        error!('Access Denied', 401)
      end
      get '/error'
      expect(last_response.body).to eql 'Access Denied'
    end

    context 'with json format' do
      shared_examples_for 'a json format api' do |error_message|
        subject { last_response.parse_json_body }

        before  { get '/error' }

        let(:app) do
          Class.new(Grape::API) do
            format :json
            get('/error') { error!(error_message, 401) }
          end
        end

        context "when error! called with #{error_message.class.name}" do
          it { is_expected.to eq('error' => 'failure') }
        end
      end

      it_behaves_like 'a json format api', 'failure'
      it_behaves_like 'a json format api', :failure
      it_behaves_like 'a json format api', { error: :failure }
    end

    context 'when rescue_from enables backtrace without original exception' do
      let(:app) do
        response_type = response_format

        Class.new(Grape::API) do
          format response_type

          rescue_from :all, backtrace: true, original_exception: false do |e|
            error!('raining dogs and cats!', 418, {}, e.backtrace, e)
          end

          get '/exception' do
            raise 'rain!'
          end
        end
      end

      before do
        get '/exception'
      end

      context 'with json response type format' do
        subject { last_response.parse_json_body }

        let(:response_format) { :json }

        it { is_expected.to include('error' => a_kind_of(String), 'backtrace' => a_kind_of(Array)) }
        it { is_expected.not_to include('original_exception') }
      end

      context 'with txt response type format' do
        subject { last_response.body }

        let(:response_format) { :txt }

        it { is_expected.to include('backtrace') }
        it { is_expected.not_to include('original_exception') }
      end

      context 'with xml response type format' do
        subject { Grape::Xml.parse(last_response.body)['error'] }

        let(:response_format) { :xml }

        it { is_expected.to have_key('backtrace') }
        it { is_expected.not_to have_key('original-exception') }
      end
    end

    context 'when rescue_from enables original exception without backtrace' do
      let(:app) do
        response_type = response_format

        Class.new(Grape::API) do
          format response_type

          rescue_from :all, backtrace: false, original_exception: true do |e|
            error!('raining dogs and cats!', 418, {}, e.backtrace, e)
          end

          get '/exception' do
            raise 'rain!'
          end
        end
      end

      before do
        get '/exception'
      end

      context 'with json response type format' do
        subject { last_response.parse_json_body }

        let(:response_format) { :json }

        it { is_expected.to include('error' => a_kind_of(String), 'original_exception' => a_kind_of(String)) }
        it { is_expected.not_to include('backtrace') }
      end

      context 'with txt response type format' do
        subject { last_response.body }

        let(:response_format) { :txt }

        it { is_expected.to include('original exception') }
        it { is_expected.not_to include('backtrace') }
      end

      context 'with xml response type format' do
        subject { Grape::Xml.parse(last_response.body)['error'] }

        let(:response_format) { :xml }

        it { is_expected.to have_key('original-exception') }
        it { is_expected.not_to have_key('backtrace') }
      end
    end

    context 'when rescue_from include backtrace and original exception' do
      let(:app) do
        response_type = response_format

        Class.new(Grape::API) do
          format response_type

          rescue_from :all, backtrace: true, original_exception: true do |e|
            error!('raining dogs and cats!', 418, {}, e.backtrace, e)
          end

          get '/exception' do
            raise 'rain!'
          end
        end
      end

      before do
        get '/exception'
      end

      context 'with json response type format' do
        subject { last_response.parse_json_body }

        let(:response_format) { :json }

        it { is_expected.to include('error' => a_kind_of(String), 'backtrace' => a_kind_of(Array), 'original_exception' => a_kind_of(String)) }
      end

      context 'with txt response type format' do
        subject { last_response.body }

        let(:response_format) { :txt }

        it { is_expected.to include('backtrace', 'original exception') }
      end

      context 'with xml response type format' do
        subject { Grape::Xml.parse(last_response.body)['error'] }

        let(:response_format) { :xml }

        it { is_expected.to have_key('backtrace') & have_key('original-exception') }
      end
    end

    context 'when rescue validation errors include backtrace and original exception' do
      let(:app) do
        response_type = response_format

        Class.new(Grape::API) do
          format response_type

          rescue_from Grape::Exceptions::ValidationErrors, backtrace: true, original_exception: true do |e|
            error!(e, 418, {}, e.backtrace, e)
          end

          params do
            requires :weather
          end
          get '/forecast' do
            'sunny'
          end
        end
      end

      before do
        get '/forecast'
      end

      context 'with json response type format' do
        subject { last_response.parse_json_body }

        let(:response_format) { :json }

        it 'does not include backtrace or original exception' do
          expect(subject).to match([{ 'messages' => ['is missing'], 'params' => ['weather'] }])
        end
      end

      context 'with txt response type format' do
        subject { last_response.body }

        let(:response_format) { :txt }

        it { is_expected.to include('backtrace', 'original exception') }
      end

      context 'with xml response type format' do
        subject { Grape::Xml.parse(last_response.body)['error'] }

        let(:response_format) { :xml }

        it { is_expected.to have_key('backtrace') & have_key('original-exception') }
      end
    end
  end

  describe '.content_type' do
    it 'sets additional content-type' do
      subject.content_type :xls, 'application/vnd.ms-excel'
      subject.get :excel do
        'some binary content'
      end
      get '/excel.xls'
      expect(last_response.content_type).to eq('application/vnd.ms-excel')
    end

    it 'allows to override content-type' do
      subject.get :content do
        content_type 'text/javascript'
        'var x = 1;'
      end
      get '/content'
      expect(last_response.content_type).to eq('text/javascript')
    end

    it 'removes existing content types' do
      subject.content_type :xls, 'application/vnd.ms-excel'
      subject.get :excel do
        'some binary content'
      end
      get '/excel.json'
      expect(last_response).to have_attributes(status: 406, body: eq(Rack::Utils.escape_html("The requested format 'txt' is not supported.")))
    end

    it "answers a browser's */* in the type it declares first, whatever order another API declared the same types in" do
      browser_accept = 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8'
      json_first = Class.new(described_class) do
        content_type :json, 'application/json'
        content_type :txt, 'text/plain'
        get(:page) { 'page' }
      end
      txt_first = Class.new(described_class) do
        content_type :txt, 'text/plain'
        content_type :json, 'application/json'
        get(:page) { 'page' }
      end

      content_types = [json_first, txt_first].map do |api|
        Rack::MockRequest.new(api).get('/page', 'HTTP_ACCEPT' => browser_accept).content_type
      end
      expect(content_types).to eq(%w[application/json text/plain])
    end
  end

  describe '.formatter' do
    context 'multiple formatters' do
      before do
        subject.formatter :json, ->(object, _env) { "{\"custom_formatter\":\"#{object[:some]}\"}" }
        subject.formatter :txt, ->(object, _env) { "custom_formatter: #{object[:some]}" }
        subject.get :simple do
          { some: 'hash' }
        end
      end

      it 'sets one formatter' do
        get '/simple.json'
        expect(last_response.body).to eql '{"custom_formatter":"hash"}'
      end

      it 'sets another formatter' do
        get '/simple.txt'
        expect(last_response.body).to eql 'custom_formatter: hash'
      end
    end

    context 'custom formatter' do
      before do
        subject.content_type :json, 'application/json'
        subject.content_type :custom, 'application/custom'
        subject.formatter :custom, ->(object, _env) { "{\"custom_formatter\":\"#{object[:some]}\"}" }
        subject.get :simple do
          { some: 'hash' }
        end
      end

      it 'uses json' do
        get '/simple.json'
        expect(last_response.body).to eql '{"some":"hash"}'
      end

      it 'uses custom formatter' do
        get '/simple.custom'
        expect(last_response.body).to eql '{"custom_formatter":"hash"}'
      end

      it 'uses custom formatter when the Accept header asks for it' do
        get '/simple', {}, 'HTTP_ACCEPT' => 'application/custom'
        expect(last_response.body).to eql '{"custom_formatter":"hash"}'
      end
    end

    context 'custom formatter class' do
      let(:custom_formatter) do
        Module.new do
          def self.call(object, _env)
            "{\"custom_formatter\":\"#{object[:some]}\"}"
          end
        end
      end

      before do
        subject.content_type :json, 'application/json'
        subject.content_type :custom, 'application/custom'
        subject.formatter :custom, custom_formatter
        subject.get :simple do
          { some: 'hash' }
        end
      end

      it 'uses json' do
        get '/simple.json'
        expect(last_response.body).to eql '{"some":"hash"}'
      end

      it 'uses custom formatter' do
        get '/simple.custom'
        expect(last_response.body).to eql '{"custom_formatter":"hash"}'
      end

      it 'uses custom formatter when the Accept header asks for it' do
        get '/simple', {}, 'HTTP_ACCEPT' => 'application/custom'
        expect(last_response.body).to eql '{"custom_formatter":"hash"}'
      end
    end
  end

  describe '.parser' do
    it 'parses data in format requested by content-type' do
      subject.format :json
      subject.post '/data' do
        { x: params[:x] }
      end
      post '/data', '{"x":42}', 'CONTENT_TYPE' => 'application/json'
      expect(last_response).to have_attributes(status: 201, body: '{"x":42}')
    end

    context 'lambda parser' do
      before do
        subject.content_type :txt, 'text/plain'
        subject.content_type :custom, 'text/custom'
        subject.parser :custom, ->(object, _env) { { object.to_sym => object.to_s.reverse } }
        subject.put :simple do
          params[:simple]
        end
      end

      ['text/custom', 'text/custom; charset=UTF-8'].each do |content_type|
        it "uses parser for #{content_type}" do
          put '/simple', 'simple', 'CONTENT_TYPE' => content_type
          expect(last_response).to have_attributes(status: 200, body: 'elpmis')
        end
      end
    end

    context 'custom parser class' do
      let(:custom_parser) do
        Module.new do
          def self.call(object, _env)
            { object.to_sym => object.to_s.reverse }
          end
        end
      end

      before do
        subject.content_type :txt, 'text/plain'
        subject.content_type :custom, 'text/custom'
        subject.parser :custom, custom_parser
        subject.put :simple do
          params[:simple]
        end
      end

      it 'uses custom parser' do
        put '/simple', 'simple', 'CONTENT_TYPE' => 'text/custom'
        expect(last_response).to have_attributes(status: 200, body: 'elpmis')
      end
    end

    if Object.const_defined? :MultiXml
      context 'multi_xml' do
        it "doesn't parse yaml" do
          subject.put :yaml do
            params[:tag]
          end
          put '/yaml', '<tag type="symbol">a123</tag>', 'CONTENT_TYPE' => 'application/xml'
          expect(last_response).to have_attributes(status: 400, body: 'Disallowed type attribute: "symbol"')
        end
      end
    else
      context 'default xml parser' do
        it 'parses symbols' do
          subject.put :yaml do
            params[:tag]
          end
          body = '<tag type="symbol">a123</tag>'
          put '/yaml', body, 'CONTENT_TYPE' => 'application/xml'
          expect(last_response).to have_attributes(status: 200, body: Grape::Xml.parse(body)['tag'].to_s)
        end
      end
    end
    context 'none parser class' do
      before do
        subject.parser :json, nil
        subject.put 'data' do
          "body: #{env[Grape::Env::API_REQUEST_BODY]}"
        end
      end

      it 'does not parse data' do
        put '/data', 'not valid json', 'CONTENT_TYPE' => 'application/json'
        expect(last_response).to have_attributes(status: 200, body: 'body: not valid json')
      end
    end
  end

  describe '.default_format' do
    before do
      subject.format :json
      subject.default_format :json
    end

    it 'returns data in default format' do
      subject.get '/data' do
        { x: 42 }
      end
      get '/data'
      expect(last_response).to have_attributes(status: 200, body: '{"x":42}')
    end

    it 'parses data in default format' do
      subject.post '/data' do
        { x: params[:x] }
      end
      post '/data', '{"x":42}', 'CONTENT_TYPE' => ''
      expect(last_response).to have_attributes(status: 201, body: '{"x":42}')
    end
  end

  describe '.default_error_status' do
    it 'allows setting default_error_status' do
      subject.rescue_from :all
      subject.default_error_status 200
      subject.get '/exception' do
        raise 'rain!'
      end
      get '/exception'
      expect(last_response).to be_successful
    end

    it 'has a default error status' do
      subject.rescue_from :all
      subject.get '/exception' do
        raise 'rain!'
      end
      get '/exception'
      expect(last_response).to be_server_error
    end

    it 'uses the default error status in error!' do
      subject.rescue_from :all
      subject.default_error_status 400
      subject.get '/exception' do
        error! 'rain!'
      end
      get '/exception'
      expect(last_response).to be_bad_request
    end

    context 'when set by the API that mounts another' do
      let(:mounted) do
        Class.new(described_class) do
          get('/error') { error! 'rain!' }
          get('/exception') { raise 'rain!' }
        end
      end

      before { subject.rescue_from :all }

      it 'applies to error! in the routes the mounted API defined first' do
        subject.default_error_status 400
        subject.mount mounted
        get '/error'
        expect(last_response).to be_bad_request
      end

      it 'applies to an exception rescued in the routes the mounted API defined first' do
        subject.default_error_status 400
        subject.mount mounted
        get '/exception'
        expect(last_response).to be_bad_request
      end

      it 'applies when set after the mount, as format and rescue_from do' do
        subject.mount mounted
        subject.default_error_status 400
        get '/error'
        expect(last_response).to be_bad_request
      end

      it "leaves the mounted API's own default error status" do
        mounted.default_error_status 422
        mounted.get('/own') { error! 'rain!' }
        subject.default_error_status 400
        subject.mount mounted
        get '/own'
        expect(last_response).to be_unprocessable
      end
    end
  end

  context 'routes' do
    describe 'empty api structure' do
      it 'returns an empty array of routes' do
        expect(subject.routes).to eq([])
      end
    end

    describe 'single method api structure' do
      before do
        subject.get :ping do
          'pong'
        end
      end

      it 'returns one route' do
        expect(subject.routes.size).to eq(1)
        route = subject.routes[0]
        expect(route.version).to be_nil
        expect(route.path).to eq('/ping(.:format)')
        expect(route.request_method).to eq(Rack::GET)
      end
    end

    describe 'a described api structure' do
      before do
        subject.desc 'block form' do
          success Object
          failure [[401, 'Unauthorized']]
        end
        subject.get('/block') { 'pong' }

        subject.desc 'keyword form', success: Object, failure: [[401, 'Unauthorized']]
        subject.get('/keyword') { 'pong' }
      end

      # The block DSL records `success`/`failure` under `entity`/`http_codes`,
      # while keyword options keep the name they were written with. A route
      # answers both readers either way.
      it 'exposes success and failure however the description spelled them' do
        subject.routes.each do |route|
          expect(route.success).to eq(Object)
          expect(route.failure).to eq([[401, 'Unauthorized']])
        end
      end
    end

    describe 'api structure with two versions and a namespace' do
      before do
        subject.version 'v1', using: :path
        subject.get 'version' do
          api.version
        end
        # version v2
        subject.version 'v2', using: :path
        subject.prefix 'p'
        subject.namespace 'n1' do
          namespace 'n2' do
            get 'version' do
              api.version
            end
          end
        end
      end

      it 'returns the latest version set' do
        expect(subject.version).to eq('v2')
      end

      it 'returns versions' do
        expect(subject.versions).to eq(%w[v1 v2])
      end

      it 'sets route paths' do
        expect(subject.routes.size).to be >= 2
        expect(subject.routes[0].path).to eq('/:version/version(.:format)')
        expect(subject.routes[1].path).to eq('/p/:version/n1/n2/version(.:format)')
      end

      it 'sets route versions' do
        expect(subject.routes[0].version).to eq('v1')
        expect(subject.routes[1].version).to eq('v2')
      end

      it 'sets a nested namespace' do
        expect(subject.routes[1].namespace).to eq('/n1/n2')
      end

      it 'sets prefix' do
        expect(subject.routes[1].prefix).to eq('p')
      end

      it 'does not carry computed attributes in the route options Hash' do
        route = subject.routes[1]
        expect(route.options).not_to have_key(:version)
        expect(route.options).not_to have_key(:namespace)
        expect(route.options).not_to have_key(:prefix)
        expect(route.options).not_to have_key(:settings)
      end
    end

    describe 'api structure with additional parameters' do
      before do
        subject.params do
          requires :token, desc: 'a token'
          optional :limit, desc: 'the limit'
        end
        subject.get 'split/:string' do
          params[:string].split(params[:token], (params[:limit] || 0).to_i)
        end
      end

      it 'splits a string' do
        get '/split/a,b,c.json', token: ','
        expect(last_response.body).to eq('["a","b","c"]')
      end

      it 'splits a string with limit' do
        get '/split/a,b,c.json', token: ',', limit: '2'
        expect(last_response.body).to eq('["a","b,c"]')
      end

      it 'sets params' do
        expect(subject.routes.map do |route|
          { params: route.params }
        end).to eq [
          {
            params: {
              'string' => '',
              'token' => { required: true, desc: 'a token' },
              'limit' => { required: false, desc: 'the limit' }
            }
          }
        ]
      end
    end

    describe 'api structure with multiple apis' do
      before do
        subject.params do
          requires :one, desc: 'a token'
          optional :two, desc: 'the limit'
        end
        subject.get 'one'

        subject.params do
          requires :three, desc: 'a token'
          optional :four, desc: 'the limit'
        end
        subject.get 'two'
      end

      it 'sets params' do
        expect(subject.routes.map do |route|
          { params: route.params }
        end).to eq [
          {
            params: {
              'one' => { required: true, desc: 'a token' },
              'two' => { required: false, desc: 'the limit' }
            }
          },
          {
            params: {
              'three' => { required: true, desc: 'a token' },
              'four' => { required: false, desc: 'the limit' }
            }
          }
        ]
      end
    end

    describe 'api structure with an api without params' do
      before do
        subject.params do
          requires :one, desc: 'a token'
          optional :two, desc: 'the limit'
        end
        subject.get 'one'

        subject.get 'two'
      end

      it 'sets params' do
        expect(subject.routes.map do |route|
          { params: route.params }
        end).to eq [
          {
            params: {
              'one' => { required: true, desc: 'a token' },
              'two' => { required: false, desc: 'the limit' }
            }
          },
          {
            params: {}
          }
        ]
      end
    end

    describe 'api with a custom route setting' do
      before do
        subject.route_setting :custom, key: 'value'
        subject.get 'one'
      end

      it 'exposed' do
        expect(subject.routes.count).to eq 1
        route = subject.routes.first
        expect(route.settings[:custom]).to eq(key: 'value')
      end
    end

    describe 'status' do
      it 'can be set to arbitrary Integer value' do
        subject.get '/foo' do
          status 210
        end
        get '/foo'
        expect(last_response.status).to eq 210
      end

      it 'can be set with a status code symbol' do
        subject.get '/foo' do
          status :see_other
        end
        get '/foo'
        expect(last_response.status).to eq 303
      end
    end
  end

  context 'desc' do
    it 'has an empty array of routes by default' do
      expect(subject.routes).to eq([])
    end

    it 'has an empty array of routes with only a description' do
      subject.desc 'grape api'
      expect(subject.routes).to eq([])
    end

    it 'describes a method' do
      subject.desc 'first method'
      subject.get :first
      expect(subject.routes.length).to eq(1)
      route = subject.routes.first
      expect(route.description).to eq('first method')
      expect(route.params).to eq({})
      expect(route.options).to be_a(Hash)
    end

    it 'has params which does not include format and version as named captures' do
      subject.version :v1, using: :path
      subject.get :first
      param_keys = subject.routes.first.params.keys
      expect(param_keys).not_to include('format')
      expect(param_keys).not_to include('version')
    end

    it 'describes methods separately' do
      subject.desc 'first method'
      subject.get :first
      subject.desc 'second method'
      subject.get :second
      expect(subject.routes.count).to eq(2)
      expect(subject.routes.map do |route|
        { description: route.description, params: route.params }
      end).to eq [
        { description: 'first method', params: {} },
        { description: 'second method', params: {} }
      ]
    end

    it 'resets desc' do
      subject.desc 'first method'
      subject.get :first
      subject.get :second
      expect(subject.routes.map do |route|
        { description: route.description, params: route.params }
      end).to eq [
        { description: 'first method', params: {} },
        { description: nil, params: {} }
      ]
    end

    it 'namespaces and describe arbitrary parameters' do
      subject.namespace 'ns' do
        desc 'ns second', foo: 'bar'
        get 'second'
      end
      expect(subject.routes.map do |route|
        { description: route.description, foo: route.options[:foo], params: route.params }
      end).to eq [
        { description: 'ns second', foo: 'bar', params: {} }
      ]
    end

    it 'includes detail' do
      subject.desc 'method', detail: 'method details'
      subject.get 'method'
      expect(subject.routes.map do |route|
        { description: route.description, detail: route.detail, params: route.params }
      end).to eq [
        { description: 'method', detail: 'method details', params: {} }
      ]
    end

    it 'describes a method with parameters' do
      subject.desc 'Reverses a string.', params: { 's' => { desc: 'string to reverse', type: 'string' } }
      subject.get 'reverse' do
        params[:s].reverse
      end
      expect(subject.routes.map do |route|
        { description: route.description, params: route.params }
      end).to eq [
        { description: 'Reverses a string.', params: { 's' => { desc: 'string to reverse', type: 'string' } } }
      ]
    end

    it 'does not inherit param descriptions in consequent namespaces' do
      subject.desc 'global description'
      subject.params do
        requires :param1
        optional :param2
      end
      subject.namespace 'ns1' do
        get
      end
      subject.params do
        optional :param2
      end
      subject.namespace 'ns2' do
        get
      end
      routes_doc = subject.routes.map do |route|
        { description: route.description, params: route.params }
      end
      expect(routes_doc).to eq [
        { description: 'global description',
          params: {
            'param1' => { required: true },
            'param2' => { required: false }
          } },
        { description: 'global description',
          params: {
            'param2' => { required: false }
          } }
      ]
    end

    it 'merges the parameters of the namespace with the parameters of the method' do
      subject.desc 'namespace'
      subject.params do
        requires :ns_param, desc: 'namespace parameter'
      end
      subject.namespace 'ns' do
        desc 'method'
        params do
          optional :method_param, desc: 'method parameter'
        end
        get 'method'
      end

      routes_doc = subject.routes.map do |route|
        { description: route.description, params: route.params }
      end
      expect(routes_doc).to eq [
        { description: 'method',
          params: {
            'ns_param' => { required: true, desc: 'namespace parameter' },
            'method_param' => { required: false, desc: 'method parameter' }
          } }
      ]
    end

    it 'merges the parameters of nested namespaces' do
      subject.desc 'ns1'
      subject.params do
        optional :ns_param, desc: 'ns param 1'
        requires :ns1_param, desc: 'ns1 param'
      end
      subject.namespace 'ns1' do
        desc 'ns2'
        params do
          requires :ns_param, desc: 'ns param 2'
          requires :ns2_param, desc: 'ns2 param'
        end
        namespace 'ns2' do
          desc 'method'
          params do
            optional :method_param, desc: 'method param'
          end
          get 'method'
        end
      end
      expect(subject.routes.map do |route|
        { description: route.description, params: route.params }
      end).to eq [
        { description: 'method',
          params: {
            'ns_param' => { required: true, desc: 'ns param 2' },
            'ns1_param' => { required: true, desc: 'ns1 param' },
            'ns2_param' => { required: true, desc: 'ns2 param' },
            'method_param' => { required: false, desc: 'method param' }
          } }
      ]
    end

    it 'groups nested params and prevents overwriting of params with same name in different groups' do
      subject.desc 'method'
      subject.params do
        group :group1, type: Array do
          optional :param1, desc: 'group1 param1 desc'
          requires :param2, desc: 'group1 param2 desc'
        end
        group :group2, type: Array do
          optional :param1, desc: 'group2 param1 desc'
          requires :param2, desc: 'group2 param2 desc'
        end
      end
      subject.get 'method'

      expect(subject.routes.map(&:params)).to eq [{
        'group1' => { required: true, type: 'Array' },
        'group1[param1]' => { required: false, desc: 'group1 param1 desc' },
        'group1[param2]' => { required: true, desc: 'group1 param2 desc' },
        'group2' => { required: true, type: 'Array' },
        'group2[param1]' => { required: false, desc: 'group2 param1 desc' },
        'group2[param2]' => { required: true, desc: 'group2 param2 desc' }
      }]
    end

    it 'uses full name of parameters in nested groups' do
      subject.desc 'nesting'
      subject.params do
        requires :root_param, desc: 'root param'
        group :nested, type: Array do
          requires :nested_param, desc: 'nested param'
        end
      end
      subject.get 'method'
      expect(subject.routes.map do |route|
        { description: route.description, params: route.params }
      end).to eq [
        { description: 'nesting',
          params: {
            'root_param' => { required: true, desc: 'root param' },
            'nested' => { required: true, type: 'Array' },
            'nested[nested_param]' => { required: true, desc: 'nested param' }
          } }
      ]
    end

    it 'allows to set the type attribute on :group element' do
      subject.params do
        group :foo, type: Array do
          optional :bar
        end
      end
      subject.get 'method'
      expect(subject.routes.map do |route|
        { description: route.description, params: route.params }
      end).to eq [
        { description: nil, params: { 'foo' => { required: true, type: 'Array' }, 'foo[bar]' => { required: false } } }
      ]
    end

    it 'parses parameters when no description is given' do
      subject.params do
        requires :one_param, desc: 'one param'
      end
      subject.get 'method'
      expect(subject.routes.map do |route|
        { description: route.description, params: route.params }
      end).to eq [
        { description: nil, params: { 'one_param' => { required: true, desc: 'one param' } } }
      ]
    end

    it 'does not symbolize params' do
      subject.desc 'Reverses a string.', params: { 's' => { desc: 'string to reverse', type: 'string' } }
      subject.get 'reverse/:s' do
        params[:s].reverse
      end
      expect(subject.routes.map do |route|
        { description: route.description, params: route.params }
      end).to eq [
        { description: 'Reverses a string.', params: { 's' => { desc: 'string to reverse', type: 'string' } } }
      ]
    end

    describe 'route params of a mounted API' do
      let(:mounted_api) do
        Class.new(described_class) do
          namespace(:mounted) { get { 'ok' } }
        end
      end

      def params_by_path(api)
        api.routes.to_h { |route| [route.pattern.origin, route.params] }
      end

      it 'documents the param its parent route_param declares on the mounted routes' do
        api = mounted_api
        subject.namespace :top do
          params { requires :x, type: String, desc: 'hello world' }
          route_param(:x) { mount api }
        end

        expect(params_by_path(subject)).to include(
          '/top/:x/mounted' => include('x' => { required: true, type: 'String', desc: 'hello world' })
        )
      end

      it 'documents the param declared by every scope between the mount and the parent at two levels' do
        inner = Class.new(described_class) do
          namespace(:inner) do
            params { requires :y, type: Integer, desc: 'inner' }
            route_param(:y) { get { 'ok' } }
          end
        end
        middle = Class.new(described_class) do
          namespace(:middle) do
            params { requires :m, type: String, desc: 'middle' }
            route_param(:m) { mount inner }
          end
        end

        subject.namespace :top do
          params { requires :x, type: String, desc: 'outer' }
          route_param(:x) { mount middle }
        end

        expect(params_by_path(subject)).to include(
          '/top/:x/middle/:m/inner/:y' => include(
            'x' => { required: true, type: 'String', desc: 'outer' },
            'm' => { required: true, type: 'String', desc: 'middle' },
            'y' => { required: true, type: 'Integer', desc: 'inner' }
          )
        )
      end

      it 'keeps the params the mounted API declares itself alongside the parent param' do
        own = Class.new(described_class) do
          namespace(:mounted) do
            params { optional :z, type: Integer, desc: 'own' }
            get { 'ok' }
          end
        end

        subject.namespace :top do
          params { requires :x, type: String, desc: 'outer' }
          route_param(:x) { mount own }
        end

        expect(params_by_path(subject)['/top/:x/mounted']).to include(
          'x' => { required: true, type: 'String', desc: 'outer' },
          'z' => { required: false, type: 'Integer', desc: 'own' }
        )
      end

      it 'lets the mounted API declaration of the same name win on its own route' do
        own = Class.new(described_class) do
          namespace(:mounted) do
            params { requires :x, type: Integer, desc: 'own x' }
            get { 'ok' }
          end
        end

        subject.namespace :top do
          params do
            requires :x, type: String, desc: 'outer'
            optional :y, type: String, desc: 'outer y'
          end
          route_param(:x) do
            get { 'ok' }
            mount own
          end
        end

        expect(params_by_path(subject)['/top/:x/mounted']).to include(
          'x' => { required: true, type: 'Integer', desc: 'own x' },
          'y' => { required: false, type: 'String', desc: 'outer y' }
        )
      end

      it 'keeps what the parent documents for a param the mounted API documents again' do
        own = Class.new(described_class) do
          desc 'own', params: { 'x' => { desc: 'own x' } }
          get { 'ok' }
        end

        subject.namespace :top do
          params { requires :x, type: String, desc: 'outer', documentation: { example: 'e' } }
          route_param(:x) { mount own }
        end

        expect(params_by_path(subject)).to include(
          '/top/:x' => { 'x' => { required: true, type: 'String', desc: 'own x', documentation: { example: 'e' } } }
        )
      end

      it 'keeps what the outer of two mounting scopes documents for a param both declare' do
        api = mounted_api
        middle = Class.new(described_class) do
          params { requires :x, type: Integer }
          route_param(:x) { mount api }
        end

        subject.params { requires :x, type: String, desc: 'outer' }
        subject.namespace(:top) { mount middle }

        expect(params_by_path(subject)).to include(
          '/top/:x/mounted' => { 'x' => { required: true, type: 'Integer', desc: 'outer' } }
        )
      end

      it 'documents each mount of the same API with its own parent declaration, and no other' do
        api = mounted_api
        subject.namespace :first do
          params { requires :x, type: String, desc: 'first' }
          route_param(:x) { mount api }
        end
        subject.namespace :second do
          params { requires :x, type: Integer, desc: 'second' }
          route_param(:x) { mount api }
        end

        expect(params_by_path(subject)).to include(
          '/first/:x/mounted' => include('x' => { required: true, type: 'String', desc: 'first' }),
          '/second/:x/mounted' => include('x' => { required: true, type: 'Integer', desc: 'second' })
        )
      end
    end
  end

  describe '.mount' do
    let(:mounted_app) { ->(_env) { [200, {}, ['MOUNTED']] } }

    context 'with a bare rack app' do
      before do
        subject.mount mounted_app => '/mounty'
      end

      it 'makes a bare Rack app available at the endpoint' do
        get '/mounty'
        expect(last_response.body).to eq('MOUNTED')
      end

      it 'anchors the routes, passing all subroutes to it' do
        get '/mounty/awesome'
        expect(last_response.body).to eq('MOUNTED')
      end

      it 'is able to cascade' do
        subject.mount lambda { |env|
          headers = {}
          headers['x-cascade'] = 'pass' unless env[Rack::PATH_INFO].include?('boo')
          [200, headers, ['Farfegnugen']]
        } => '/'

        get '/boo'
        expect(last_response.body).to eq('Farfegnugen')
        get '/mounty'
        expect(last_response.body).to eq('MOUNTED')
      end

      it 'answers 404 when the app declines with x-cascade' do
        subject.mount ->(_env) { [404, { 'x-cascade' => 'pass' }, ['declined']] } => '/declining'
        get '/declining'
        expect(last_response).to have_attributes(status: 404, body: '404 Not Found')
      end

      it 'is routed for any method' do
        expect(subject.routes.map(&:request_method)).to eq(['*'])
      end

      it 'answers every method without being told what the path allows' do
        subject.mount ->(env) { [200, {}, ["#{env[Rack::REQUEST_METHOD]} #{env.key?(Grape::Env::GRAPE_ALLOWED_METHODS)}"]] } => '/echo'
        post '/echo/x'
        expect(last_response.body).to eq('POST false')
        options '/echo/x'
        expect(last_response.body).to eq('OPTIONS false')
      end

      it 'answers ahead of a catch-all declared after it' do
        subject.route(:any, '*path') { 'catch-all' }
        get '/mounty/awesome'
        expect(last_response.body).to eq('MOUNTED')
        get '/elsewhere'
        expect(last_response.body).to eq('catch-all')
      end

      it 'answers a method its path has no route for' do
        subject.get('mounty/special') { 'grape' }
        get '/mounty/special'
        expect(last_response.body).to eq('grape')
        post '/mounty/special'
        expect(last_response.body).to eq('MOUNTED')
      end

      it 'takes a prefix declared after it' do
        subject.prefix :api
        get '/api/mounty'
        expect(last_response.body).to eq('MOUNTED')
      end
    end

    context 'with a bare rack app mounted after a catch-all' do
      it 'answers behind the catch-all' do
        subject.route(:any, '*path') { 'catch-all' }
        subject.mount mounted_app => '/mounty'
        get '/mounty'
        expect(last_response.body).to eq('catch-all')
      end
    end

    context 'without a hash' do
      it 'calls through setting the route to "/"' do
        subject.mount mounted_app
        get '/'
        expect(last_response.body).to eq('MOUNTED')
      end
    end

    context 'with a bare rack app mounted under authentication' do
      it 'warns that the mount is not covered by the auth middleware' do
        subject.http_basic { |_u, _p| false }
        subject.mount mounted_app => '/mounty'
        expect { get '/mounty' }.to output(/not authenticated by Grape/).to_stderr
        expect(last_response.body).to eq('MOUNTED')
      end

      it 'does not warn for a bare rack app mounted without authentication' do
        subject.mount mounted_app => '/mounty'
        expect { get '/mounty' }.not_to output.to_stderr
      end

      it 'does not warn for a mounted Grape API under authentication' do
        inner = Class.new(described_class) { get('/inner') { 'inner' } }
        subject.http_basic { |_u, _p| false }
        subject.mount inner => '/sub'
        expect { get '/sub/inner' }.not_to output.to_stderr
      end
    end

    describe 'the mounted endpoint' do
      it 'exposes the mounted app through #mounted_app' do
        subject.mount mounted_app => '/mounty'
        expect(subject.endpoints.last.mounted_app).to be(mounted_app)
      end

      it 'reports nil #mounted_app for a plain block endpoint' do
        subject.get('/plain') { 'hi' }
        expect(subject.endpoints.last.mounted_app).to be_nil
      end

      it 'exposes the path it was mounted at through #path' do
        subject.mount mounted_app => '/mounty'
        expect(subject.endpoints.last.path).to eq(['/mounty'])
      end

      it 'exposes the paths of a plain block endpoint through #path' do
        subject.get(%w[/plain /other]) { 'hi' }
        expect(subject.endpoints.last.path).to eq(%w[/plain /other])
      end

      it 'still surfaces the mounted app on the options Hash' do
        subject.mount mounted_app => '/mounty'
        expect(subject.endpoints.last.options[:app]).to be(mounted_app)
      end
    end

    # `Grape::API.refresh_mount_step` replays every mount through the private
    # `refresh_mounted_api` whenever a class-level method runs after the mount,
    # which has to replace the endpoint rather than add a second one.
    context 'when a class-level method runs after a mount' do
      let(:app) { Class.new(described_class) { get('/x') { 'x' } } }

      it 'replaces the mounted endpoint instead of duplicating it' do
        subject.mount app => '/thing'
        expect { subject.format :json }.not_to(change { subject.endpoints.count })
      end

      it 'does not confuse two distinct apps that share a name' do
        other = Class.new(described_class) { get('/y') { 'y' } }
        # Force a #to_s collision to prove the refresh keys off the base API
        # identity rather than the string representation.
        allow(app).to receive(:to_s).and_return('SameName')
        allow(other).to receive(:to_s).and_return('SameName')

        subject.mount app => '/thing'
        subject.mount other => '/thing'
        expect { subject.format :json }.not_to(change { subject.endpoints.count })
        expect(subject.endpoints.count).to eq(2)
      end

      it 'duplicates the endpoint when the same app is mounted twice' do
        subject.mount app => '/thing'
        expect { subject.mount app => '/thing' }
          .to change { subject.endpoints.count }.by(1)
      end

      # A read answers a setting and changes none. Recorded as a setup step,
      # it refreshed the mounts, discarding the compiled API.
      it 'keeps the compiled API when a setting is read' do
        subject.version 'v1', using: :path
        subject.prefix :api
        subject.mount app => '/thing'
        compiled = subject.compile!

        expect([subject.version, subject.prefix, subject.format]).to eq(['v1', 'api', nil])
        expect(subject.compile!).to be(compiled)
      end

      it 'keeps the compiled API when a setting is read by its key (#2071)' do
        subject.namespace_setting :a, 1
        subject.global_setting :b, 2
        subject.mount app => '/thing'
        subject.route_setting :c, 3
        compiled = subject.compile!

        expect([subject.namespace_setting(:a), subject.global_setting(:b), subject.route_setting(:c)]).to eq([1, 2, 3])
        expect(subject.compile!).to be(compiled)
      end

      # Given a value as well, the same method writes it, so it is recorded and
      # replayed on every mount of the API.
      it 'writes a setting given by its key on every mount of the API' do
        app.namespace_setting :a, 1
        subject.mount app => '/thing'

        expect(app.namespace_setting(:a)).to eq(1)
      end

      # Called with no argument, +get+ still declares a route, so it is recorded
      # like any step and replayed on every mount of the API.
      it 'declares a route written with no argument on every mount of the API' do
        first = Class.new(described_class)
        first.mount app => '/one'
        second = Class.new(described_class)
        second.mount app => '/two'
        app.get

        expect(Rack::MockRequest.new(first).get('/one').status).to eq(200)
      end

      # Each step after a mount re-mounts it with a new instance of the mounted
      # API; the one it replaces is served no more, so its API lets go of it.
      it 'keeps no instance of the mounted API that a refresh replaced' do
        subject.mount app => '/thing'
        3.times { |i| subject.get("/r#{i}") { 'r' } }

        expect(app.instances.size).to eq(2) # its own and the one mounted here
        expect(Rack::MockRequest.new(subject).get('/thing/x').status).to eq(200)
      end

      it 'keeps no instance of an API mounted inside one that a refresh replaced' do
        inner = Class.new(described_class) { get('/i') { 'i' } }
        app.mount inner => '/inner'
        subject.mount app => '/thing'
        3.times { |i| subject.get("/r#{i}") { 'r' } }

        # Its own, the one mounted in app itself, and the one in the copy of app mounted here.
        expect(inner.instances.size).to eq(3)
        expect(Rack::MockRequest.new(subject).get('/thing/inner/i').status).to eq(200)
      end

      # Matching a mount reads the base of the API it names; recorded as a setup
      # step, that read refreshed every mount below it again (#2945).
      it 'does not record a setup step on an API mounted below the refreshed mount' do
        middle = Class.new(described_class)
        middle.mount app => '/thing'
        subject.mount middle => '/middle'

        expect(app).not_to receive(:add_setup)
        subject.format :json
      end
    end

    context 'when mount is passed refresh_already_mounted' do
      let(:app) { Class.new(described_class) { get('/x') { 'x' } } }

      it 'is deprecated' do
        subject.mount app => '/thing'
        expect { subject.mount({ app => '/thing' }, refresh_already_mounted: true) }
          .to raise_error(ActiveSupport::DeprecationException, /refresh_already_mounted/)
      end

      it 'still replaces the endpoint when deprecations are silenced' do
        subject.mount app => '/thing'
        Grape.deprecator.silence do
          expect { subject.mount({ app => '/thing' }, refresh_already_mounted: true) }
            .not_to(change { subject.endpoints.count })
        end
      end
    end

    context 'mounting an API' do
      it 'applies the settings of the mounting api' do
        subject.version 'v1', using: :path

        subject.namespace :cool do
          app = Class.new(Grape::API) # rubocop:disable RSpec/DescribedClass
          app.get('/awesome') do
            'yo'
          end

          mount app
        end

        get '/v1/cool/awesome'
        expect(last_response.body).to eq('yo')
      end

      it 'applies the settings to nested mounted apis' do
        subject.version 'v1', using: :path

        subject.namespace :cool do
          inner_app = Class.new(Grape::API) # rubocop:disable RSpec/DescribedClass
          inner_app.get('/awesome') do
            'yo'
          end

          app = Class.new(Grape::API) # rubocop:disable RSpec/DescribedClass
          app.mount inner_app
          mount app
        end

        get '/v1/cool/awesome'
        expect(last_response.body).to eq('yo')
      end

      context 'when some rescues are defined by mounted' do
        it 'inherits parent rescues' do
          subject.rescue_from :all do |e|
            error!("rescued from #{e.message}", 202)
          end

          app = Class.new(described_class)

          subject.namespace :mounted do
            app.rescue_from ArgumentError
            app.get('/fail') { raise 'doh!' }
            mount app
          end

          get '/mounted/fail'
          expect(last_response).to have_attributes(status: 202, body: 'rescued from doh!')
        end

        it 'prefers rescues defined by mounted if they rescue similar error class' do
          subject.rescue_from StandardError do
            error!('outer rescue')
          end

          app = Class.new(described_class)

          subject.namespace :mounted do
            rescue_from StandardError do
              error!('inner rescue')
            end
            app.get('/fail') { raise 'doh!' }
            mount app
          end

          get '/mounted/fail'
          expect(last_response.body).to eq('inner rescue')
        end

        it 'prefers rescues defined by mounted even if outer is more specific' do
          subject.rescue_from ArgumentError do
            error!('outer rescue')
          end

          app = Class.new(described_class)

          subject.namespace :mounted do
            rescue_from StandardError do
              error!('inner rescue')
            end
            app.get('/fail') { raise ArgumentError.new }
            mount app
          end

          get '/mounted/fail'
          expect(last_response.body).to eq('inner rescue')
        end

        it 'prefers more specific rescues defined by mounted' do
          subject.rescue_from StandardError do
            error!('outer rescue')
          end

          app = Class.new(described_class)

          subject.namespace :mounted do
            rescue_from ArgumentError do
              error!('inner rescue')
            end
            app.get('/fail') { raise ArgumentError.new }
            mount app
          end

          get '/mounted/fail'
          expect(last_response.body).to eq('inner rescue')
        end

        it 'prefers a rescue_from :all defined by mounted over an outer class handler' do
          subject.rescue_from ArgumentError do
            error!('outer rescue')
          end

          app = Class.new(described_class)

          subject.namespace :mounted do
            rescue_from :all do
              error!('inner rescue')
            end
            app.get('/fail') { raise ArgumentError.new }
            mount app
          end

          get '/mounted/fail'
          expect(last_response.body).to eq('inner rescue')
        end

        it 'prefers class handlers defined by mounted over its rescue_from :all' do
          subject.rescue_from :all do
            error!('outer rescue')
          end

          app = Class.new(described_class)

          subject.namespace :mounted do
            rescue_from :all do
              error!('inner catch-all')
            end
            rescue_from ArgumentError do
              error!('inner rescue')
            end
            app.get('/fail') { raise ArgumentError.new }
            mount app
          end

          get '/mounted/fail'
          expect(last_response.body).to eq('inner rescue')
        end

        it 'leaves what a rescue_from :all defined by mounted does not catch to the outer handlers' do
          subject.rescue_from Exception do |e|
            error!("outer rescue of #{e.class}")
          end

          app = Class.new(described_class)

          subject.namespace :mounted do
            rescue_from :all do |e|
              error!("inner rescue of #{e.class}")
            end
            app.get('/standard') { raise ArgumentError.new }
            app.get('/script') { raise NotImplementedError.new }
            mount app
          end

          get '/mounted/standard'
          expect(last_response.body).to eq('inner rescue of ArgumentError')
          get '/mounted/script'
          expect(last_response.body).to eq('outer rescue of NotImplementedError')
        end

        it 'hands an exception raised by a rescue_from :all defined by mounted to an outer class handler' do
          subject.rescue_from ArgumentError do |e|
            error!("outer rescue of #{e.message}")
          end

          app = Class.new(described_class)

          subject.namespace :mounted do
            rescue_from :all do
              raise ArgumentError, 'translated'
            end
            app.get('/fail') { raise 'doh!' }
            mount app
          end

          get '/mounted/fail'
          expect(last_response.body).to eq('outer rescue of translated')
        end
      end

      it 'collects the routes of the mounted api' do
        subject.namespace :cool do
          app = Class.new(Grape::API) # rubocop:disable RSpec/DescribedClass
          app.get('/awesome')
          app.post('/sauce')
          mount app
        end
        expect(subject.routes.size).to eq(2)
        expect(subject.routes.first.path).to include('/cool/awesome')
        expect(subject.routes.last.path).to include('/cool/sauce')
      end

      it 'mounts on a path' do
        subject.namespace :cool do
          app = Class.new(Grape::API) # rubocop:disable RSpec/DescribedClass
          app.get '/awesome' do
            'sauce'
          end
          mount app => '/mounted'
        end
        get '/mounted/cool/awesome'
        expect(last_response).to have_attributes(status: 200, body: 'sauce')
      end

      it 'does not forward unknown subpaths to a mounted API' do
        subject.namespace :cool do
          app = Class.new(Grape::API) # rubocop:disable RSpec/DescribedClass
          app.get('/awesome') { 'sauce' }
          mount app
        end

        get '/cool/awesome'
        expect(last_response).to be_successful
        get '/cool/awesome/subpath'
        expect(last_response).to be_not_found
        get '/cool/unknown'
        expect(last_response).to be_not_found
      end

      it 'mounts on a nested path' do
        app1 = Class.new(described_class)
        app2 = Class.new(described_class)
        app2.get '/nice' do
          'play'
        end
        # NOTE: that the reverse won't work, mount from outside-in
        app3 = subject
        app3.mount app1 => '/app1'
        app1.mount app2 => '/app2'
        get '/app1/app2/nice'
        expect(last_response).to have_attributes(status: 200, body: 'play')
        options '/app1/app2/nice'
        expect(last_response).to be_no_content
      end

      it 'responds to options' do
        app = Class.new(described_class)
        app.get '/colour' do
          'red'
        end
        app.namespace :pears do
          get '/colour' do
            'green'
          end
        end
        subject.namespace :apples do
          mount app
        end

        get '/apples/colour'
        expect(last_response).to have_attributes(status: 200, body: 'red')
        options '/apples/colour'
        expect(last_response).to be_no_content
        get '/apples/pears/colour'
        expect(last_response).to have_attributes(status: 200, body: 'green')
        options '/apples/pears/colour'
        expect(last_response).to be_no_content
      end

      it 'responds to options with path versioning' do
        subject.version 'v1', using: :path
        subject.namespace :apples do
          app = Class.new(Grape::API) # rubocop:disable RSpec/DescribedClass
          app.get('/colour') do
            'red'
          end
          mount app
        end

        get '/v1/apples/colour'
        expect(last_response).to have_attributes(status: 200, body: 'red')
        options '/v1/apples/colour'
        expect(last_response).to be_no_content
      end

      it 'mounts a versioned API with nested resources' do
        api = Class.new(described_class) do
          version 'v1'
          resources :users do
            get :hello do
              'hello users'
            end
          end
        end
        subject.mount api

        get '/v1/users/hello'
        expect(last_response.body).to eq('hello users')
      end

      it 'mounts a prefixed API with nested resources' do
        api = Class.new(described_class) do
          prefix 'api'
          resources :users do
            get :hello do
              'hello users'
            end
          end
        end
        subject.mount api

        get '/api/users/hello'
        expect(last_response.body).to eq('hello users')
      end

      it 'applies format to a mounted API with nested resources' do
        api = Class.new(described_class) do
          format :json
          resources :users do
            get do
              { users: true }
            end
          end
        end
        subject.mount api

        get '/users'
        expect(last_response.parse_json_body).to eq({ 'users' => true })
      end

      it 'applies auth to a mounted API with nested resources' do
        api = Class.new(described_class) do
          format :json
          http_basic do |username, password|
            username == 'username' && password == 'password'
          end
          resources :users do
            get do
              { users: true }
            end
          end
        end
        subject.mount api

        get '/users'
        expect(last_response).to be_unauthorized

        get '/users', {}, 'HTTP_AUTHORIZATION' => encode_basic_auth('username', 'password')
        expect(last_response.parse_json_body).to eq({ 'users' => true })
      end

      it 'mounts multiple versioned APIs with nested resources' do
        api1 = Class.new(described_class) do
          version 'one', using: :header, vendor: 'test'
          resources :users do
            get :hello do
              'one'
            end
          end
        end

        api2 = Class.new(described_class) do
          version 'two', using: :header, vendor: 'test'
          resources :users do
            get :hello do
              'two'
            end
          end
        end

        subject.mount api1
        subject.mount api2

        versioned_get '/users/hello', 'one', using: :header, vendor: 'test'
        expect(last_response.body).to eq('one')
        versioned_get '/users/hello', 'two', using: :header, vendor: 'test'
        expect(last_response.body).to eq('two')
      end

      it 'recognizes potential versions with mounted path' do
        a = Class.new(described_class) do
          version :v1, using: :path

          get '/hello' do
            'hello'
          end
        end

        b = Class.new(described_class) do
          version :v1, using: :path

          get '/world' do
            'world'
          end
        end

        subject.mount a => '/one'
        subject.mount b => '/two'

        get '/one/v1/hello'
        expect(last_response).to be_successful

        get '/two/v1/world'
        expect(last_response).to be_successful
      end

      context 'when mounting class extends a subclass of Grape::API' do
        it 'mounts APIs with the same superclass' do
          base_api = Class.new(described_class)
          a = Class.new(base_api)
          b = Class.new(base_api)

          expect { a.mount b }.not_to raise_error
        end
      end

      context 'when including a module' do
        let(:included_module) do
          Module.new do
            def self.included(base)
              base.extend(ClassMethods)
            end
          end
        end

        before do
          stub_const(
            'ClassMethods',
            Module.new do
              def my_method
                @test = true
              end
            end
          )
        end

        it 'correctlies include module in nested mount' do
          module_to_include = included_module
          v1 = Class.new(described_class) do
            version :v1, using: :path
            include module_to_include

            my_method
          end
          v2 = Class.new(described_class) do
            version :v2, using: :path
          end
          segment_base = Class.new(described_class) do
            mount v1
            mount v2
          end

          Class.new(described_class) do
            mount segment_base
          end

          expect(v1.my_method).to be_truthy
        end
      end
    end
  end

  describe '.endpoints' do
    it 'adds one for each route created' do
      subject.get '/'
      subject.post '/'
      expect(subject.endpoints.size).to eq(2)
    end
  end

  describe '.change!' do
    it 'invalidates any compiled instance' do
      # Once to pick the served instance, then once per compile!.
      expect(Grape::API::Instance.singleton_class::LOCK).to receive(:synchronize).and_call_original.exactly(3).times
      subject.compile!
      subject.change!
      subject.compile!
    end
  end

  describe '.endpoint' do
    before do
      subject.format :json
      subject.get '/endpoint/options' do
        {
          path: route.path,
          source_location: source.source_location
        }
      end
    end

    it 'path' do
      get '/endpoint/options'
      options = last_response.parse_json_body
      expect(options['path']).to eq('/endpoint/options(.json)')
      expect(options['source_location'][0]).to include 'api_spec.rb'
      expect(options['source_location'][1].to_i).to be > 0
    end
  end

  describe '#route' do
    context 'plain' do
      before do
        subject.get '/' do
          route.path
        end
        subject.get '/path' do
          route.path
        end
      end

      it 'provides access to route info' do
        get '/'
        expect(last_response.body).to eq('/(.:format)')
        get '/path'
        expect(last_response.body).to eq('/path(.:format)')
      end
    end

    context 'with desc' do
      before do
        subject.desc 'returns description'
        subject.get '/description' do
          route.description
        end
        subject.desc 'returns parameters', params: { 'x' => 'y' }
        subject.get '/params/:id' do
          route.params[params[:id]]
        end
      end

      it 'returns route description' do
        get '/description'
        expect(last_response.body).to eq('returns description')
      end

      it 'returns route parameters' do
        get '/params/x'
        expect(last_response.body).to eq('y')
      end
    end
  end

  # Media types are case-insensitive (RFC 9110 §8.3.1). The registered ones are
  # spelled in lower case and matched literally, so a differently-cased Accept
  # used to find nothing: content negotiation fell through to the default format
  # and header versioning behaved as though no version had been asked for.
  describe 'a differently-cased Accept header' do
    it 'still negotiates the content type' do
      subject.content_type :json, 'application/json'
      subject.content_type :txt, 'text/plain'
      subject.default_format :json
      subject.get('/x') { { a: 1 } }

      get '/x', {}, 'HTTP_ACCEPT' => 'TEXT/PLAIN'
      expect(last_response.headers[Rack::CONTENT_TYPE]).to eq('text/plain')
    end

    it 'still resolves the version of a vendor media type' do
      subject.version 'v1', using: :header, vendor: 'twitter'
      subject.format :json
      subject.get('/x') { env[Grape::Env::API_VERSION] }

      get '/x', {}, 'HTTP_ACCEPT' => 'APPLICATION/VND.TWITTER-V1+JSON'
      expect(last_response).to have_attributes(status: 200, parse_json_body: 'v1')
    end
  end

  describe '.format' do
    context ':txt' do
      before do
        subject.format :txt
        subject.content_type :json, 'application/json'
        subject.get '/meaning_of_life' do
          { meaning_of_life: 42 }
        end
      end

      it 'forces txt without an extension' do
        get '/meaning_of_life'
        expect(last_response.body).to eq({ meaning_of_life: 42 }.to_s)
      end

      it 'does not force txt with an extension' do
        get '/meaning_of_life.json'
        expect(last_response.parse_json_body).to eq({ 'meaning_of_life' => 42 })
      end

      it 'forces txt from a non-accepting header' do
        get '/meaning_of_life', {}, 'HTTP_ACCEPT' => 'application/json'
        expect(last_response.body).to eq({ meaning_of_life: 42 }.to_s)
      end
    end

    context ':txt only' do
      before do
        subject.format :txt
        subject.get '/meaning_of_life' do
          { meaning_of_life: 42 }
        end
      end

      it 'forces txt without an extension' do
        get '/meaning_of_life'
        expect(last_response.body).to eq({ meaning_of_life: 42 }.to_s)
      end

      it 'accepts specified extension' do
        get '/meaning_of_life.txt'
        expect(last_response.body).to eq({ meaning_of_life: 42 }.to_s)
      end

      it 'does not accept extensions other than specified' do
        get '/meaning_of_life.json'
        expect(last_response).to be_not_found
      end

      it 'forces txt from a non-accepting header' do
        get '/meaning_of_life', {}, 'HTTP_ACCEPT' => 'application/json'
        expect(last_response.body).to eq({ meaning_of_life: 42 }.to_s)
      end
    end

    context ':json' do
      before do
        subject.format :json
        subject.content_type :txt, 'text/plain'
        subject.get '/meaning_of_life' do
          { meaning_of_life: 42 }
        end
      end

      it 'forces json without an extension' do
        get '/meaning_of_life'
        expect(last_response.parse_json_body).to eq({ 'meaning_of_life' => 42 })
      end

      it 'does not force json with an extension' do
        get '/meaning_of_life.txt'
        expect(last_response.body).to eq({ meaning_of_life: 42 }.to_s)
      end

      it 'forces json from a non-accepting header' do
        get '/meaning_of_life', {}, 'HTTP_ACCEPT' => 'text/html'
        expect(last_response.parse_json_body).to eq({ 'meaning_of_life' => 42 })
      end

      it 'can be overwritten with an explicit api_format' do
        subject.get '/meaning_of_life_with_content_type' do
          api_format :txt
          { meaning_of_life: 42 }.to_s
        end
        get '/meaning_of_life_with_content_type'
        expect(last_response.body).to eq({ meaning_of_life: 42 }.to_s)
      end

      it 'raised :error from middleware' do
        middleware = Class.new(Grape::Middleware::Base) do
          def before
            throw :error, message: 'Unauthorized', status: 500
          end
        end
        # A scope of its own, so that the middleware leaves the context's route alone.
        subject.namespace do
          use middleware
          get
        end
        get '/'
        expect(last_response).to have_attributes(status: 500, parse_json_body: { 'error' => 'Unauthorized' })
      end
    end

    context ':json only' do
      before { subject.format :json }

      it "sends Grape's media type for an explicit api_format the API does not declare" do
        subject.get '/plain' do
          api_format :txt
          'plain'
        end
        get '/plain'
        expect(last_response).to have_attributes(headers: include('Content-Type' => 'text/plain'), body: 'plain')
      end

      it 'leaves the content type out for an explicit api_format with no media type' do
        subject.formatter :csv, ->(object, _env) { object.to_s }
        subject.get '/csv' do
          api_format :csv
          'a,b'
        end
        get '/csv'
        expect(last_response.headers).not_to have_key('Content-Type')
        expect(last_response.body).to eq('a,b')
      end

      it 'renders an error after an explicit api_format the API does not declare in its media type' do
        subject.get '/plain_error' do
          api_format :txt
          error!('a < b', 400)
        end
        get '/plain_error'
        expect(last_response).to have_attributes(headers: include('Content-Type' => 'text/plain'), body: 'a < b')
      end
    end

    context ':serializable_hash' do
      before do
        stub_const(
          'SerializableHashExample',
          Class.new do
            def serializable_hash
              { abc: 'def' }
            end
          end
        )

        subject.format :serializable_hash
      end

      it 'instance' do
        subject.get '/example' do
          SerializableHashExample.new
        end
        get '/example'
        expect(last_response.body).to eq('{"abc":"def"}')
      end

      it 'root' do
        subject.get '/example' do
          { 'root' => SerializableHashExample.new }
        end
        get '/example'
        expect(last_response.body).to eq('{"root":{"abc":"def"}}')
      end

      it 'array' do
        subject.get '/examples' do
          [SerializableHashExample.new, SerializableHashExample.new]
        end
        get '/examples'
        expect(last_response.body).to eq('[{"abc":"def"},{"abc":"def"}]')
      end
    end

    context ':xml' do
      before do
        subject.format :xml
      end

      it 'string' do
        subject.get '/example' do
          'example'
        end
        get '/example'
        expect(last_response).to have_attributes(status: 500, body: <<~XML)
          <?xml version="1.0" encoding="UTF-8"?>
          <error>
            <message>cannot convert String to xml</message>
          </error>
        XML
      end

      it 'hash' do
        subject.get '/example' do
          {
            example1: 'example1',
            example2: 'example2'
          }
        end
        get '/example'
        expect(last_response).to have_attributes(status: 200, body: <<~XML)
          <?xml version="1.0" encoding="UTF-8"?>
          <hash>
            <example1>example1</example1>
            <example2>example2</example2>
          </hash>
        XML
      end

      it 'array' do
        subject.get '/example' do
          %w[example1 example2]
        end
        get '/example'
        expect(last_response).to have_attributes(status: 200, body: <<~XML)
          <?xml version="1.0" encoding="UTF-8"?>
          <strings type="array">
            <string>example1</string>
            <string>example2</string>
          </strings>
        XML
      end

      it 'raised :error from middleware' do
        middleware = Class.new(Grape::Middleware::Base) do
          def before
            throw :error, message: 'Unauthorized', status: 500
          end
        end
        subject.use middleware
        subject.get
        get '/'
        expect(last_response).to have_attributes(status: 500, body: <<~XML)
          <?xml version="1.0" encoding="UTF-8"?>
          <error>
            <message>Unauthorized</message>
          </error>
        XML
      end
    end

    context 'a negotiated format that cannot render the body' do
      before do
        subject.get('/string') { 'example' }
      end

      it 'answers in the default format for an Accept header' do
        get '/string', {}, 'HTTP_ACCEPT' => 'application/xml'
        expect(last_response).to have_attributes(status: 200, content_type: 'text/plain', body: 'example')
      end

      it "answers in the default format for axios's Accept header" do
        get '/string', {}, 'HTTP_ACCEPT' => 'application/json, text/plain, */*'
        expect(last_response).to have_attributes(status: 200, body: 'example')
      end

      it 'answers in the default format for an extension' do
        get '/string.xml'
        expect(last_response).to have_attributes(status: 200, content_type: 'text/plain')
      end

      it 'answers in a declared default format' do
        subject.namespace :json do
          default_format :json
          get('string') { 'example' }
        end
        get '/json/string', {}, 'HTTP_ACCEPT' => 'application/xml'
        expect(last_response).to have_attributes(status: 200, content_type: 'application/json', body: '"example"')
      end

      it 'still renders a body the format can render' do
        subject.get('/hash') { { a: 1 } }
        get '/hash', {}, 'HTTP_ACCEPT' => 'application/xml'
        expect(last_response).to have_attributes(content_type: 'application/xml', body: include('<a type="integer">1</a>'))
      end

      it 'fails when the endpoint set the content type' do
        subject.get('/typed') do
          content_type 'application/xml'
          'example'
        end
        get '/typed', {}, 'HTTP_ACCEPT' => 'application/xml'
        expect(last_response).to be_server_error
      end

      it 'fails when the endpoint picked the format' do
        subject.get('/picked') do
          api_format :xml
          'example'
        end
        get '/picked', {}, 'HTTP_ACCEPT' => 'application/json'
        expect(last_response).to be_server_error
      end
    end
  end

  describe 'a configuration compared where the API is declared' do
    let(:mountable) { Class.new(described_class) }

    it 'raises rather than leave out an http_basic declared in a given' do
      expect do
        mountable.given(mountable.configuration[:secure] == true) { http_basic { |_user, _password| false } }
      end.to raise_error(Grape::Exceptions::UnevaluatedConfiguration)
    end

    it 'raises rather than leave out a given whose condition is negated' do
      expect do
        mountable.given(!mountable.configuration[:public]) { http_basic { |_user, _password| false } }
      end.to raise_error(Grape::Exceptions::UnevaluatedConfiguration)
    end

    it 'compares the value in a mounted block' do
      mountable.mounted { http_basic { |_user, _password| false } if configuration[:secure] == true }
      mountable.get('/secret') { 'secret' }
      subject.mount mountable, with: { secure: true }

      get '/secret'
      expect(last_response).to be_unauthorized
    end

    it 'compares the value in a namespace block' do
      mountable.namespace(:admin) do
        http_basic { |_user, _password| false } unless configuration[:public] == true
        get('/secret') { 'secret' }
      end
      subject.mount mountable, with: { public: false }

      get '/admin/secret'
      expect(last_response).to be_unauthorized
    end

    it 'compares the value in a route' do
      mountable.get('/secure') { (configuration[:secure] == true).to_s }
      subject.mount mountable, with: { secure: true }

      get '/secure'
      expect(last_response.body).to eq 'true'
    end
  end

  describe '.configure' do
    context 'when given a block' do
      it 'returns self' do
        expect(subject.configure { nil }).to be subject
      end

      it 'calls the block passing the config' do
        call = [false, nil]
        subject.configure do |config|
          call = [true, config]
        end

        expect(call[0]).to be true
        expect(call[1]).not_to be_nil
      end
    end

    context 'when not given a block' do
      it 'returns a configuration object' do
        expect(subject.configure).to respond_to(:[], :[]=)
      end
    end

    it 'allows configuring the api' do
      subject.configure do |config|
        config[:hello] = 'hello'
        config[:bread] = 'bread'
      end

      subject.get '/hello-bread' do
        "#{configuration[:hello]} #{configuration[:bread]}"
      end

      get '/hello-bread'
      expect(last_response.body).to eq 'hello bread'
    end

    it 'still applies a configuration set after its routes were listed' do
      subject.params { requires :role, values: configuration[:roles] }
      subject.get('/secret') { 'secret' }

      expect(subject.routes.map(&:path)).to eq ['/secret(.:format)']
      subject.configuration[:roles] = %w[user]

      get '/secret', role: 'admin'
      expect(last_response).to be_bad_request
    end

    context 'when a class-level declaration reads the configuration' do
      let(:credentials) { proc { |user, password| user == 'admin' && password == 'secret' } }

      before do
        subject.http_basic(realm: subject.configuration[:realm], &credentials)
        subject.get('/secret') { configuration[:realm] }
        subject.configure { |config| config[:realm] = 'Configured' }
      end

      it 'asks for the credentials of an http_basic declared with it' do
        get '/secret'
        expect(last_response).to have_attributes(status: 401, headers: include('www-authenticate' => 'Basic realm="Configured"'))
      end

      it 'rejects the wrong credentials' do
        basic_authorize 'admin', 'wrong'
        get '/secret'
        expect(last_response).to be_unauthorized
      end

      it 'serves the right credentials' do
        basic_authorize 'admin', 'secret'
        get '/secret'
        expect(last_response).to have_attributes(status: 200, body: 'Configured')
      end

      it 'asks for them from an instance of the API' do
        response = Rack::MockRequest.new(subject.new).get('/secret')
        expect(response).to be_unauthorized
      end

      it 'lists a route whose path is read from it' do
        subject.get(subject.configuration[:path]) { 'found' }
        subject.configure { |config| config[:path] = '/found' }

        expect(subject.routes.map(&:path)).to eq ['/secret(.:format)', '/found(.:format)']
      end

      it 'recognizes a route whose path is read from it' do
        subject.get(subject.configuration[:path]) { 'found' }
        subject.configure { |config| config[:path] = '/found' }

        expect(subject.recognize_path('/found')).not_to be_nil
        basic_authorize 'admin', 'secret'
        get '/found'
        expect(last_response.body).to eq 'found'
      end
    end

    it 'asks for the credentials of an http_basic declared after it' do
      subject.configure { |config| config[:realm] = 'Configured' }
      subject.http_basic(realm: subject.configuration[:realm]) { |_user, _password| true }
      subject.get('/secret') { 'secret' }

      get '/secret'
      expect(last_response).to have_attributes(status: 401, headers: include('www-authenticate' => 'Basic realm="Configured"'))
    end

    it 'asks for the credentials of an http_basic declared in a mounted block' do
      subject.mounted { http_basic { |_user, _password| true } }
      subject.get('/secret') { 'secret' }

      get '/secret'
      expect(last_response).to be_unauthorized
    end

    it 'asks for the credentials of an http_basic declared in a given block' do
      subject.configure { |config| config[:secure] = true }
      subject.given(subject.configuration[:secure]) { http_basic { |_user, _password| true } }
      subject.get('/secret') { 'secret' }

      get '/secret'
      expect(last_response).to be_unauthorized
    end

    it 'leaves out a given block whose condition is not configured' do
      subject.given(subject.configuration[:secure]) { http_basic { |_user, _password| true } }
      subject.get('/secret') { 'secret' }

      get '/secret'
      expect(last_response).to be_ok
    end

    it 'applies the values a params block read from it before it was set' do
      subject.params { requires :role, values: configuration[:roles] }
      subject.get('/secret') { 'secret' }
      subject.configure { |config| config[:roles] = %w[user] }

      get '/secret', role: 'admin'
      expect(last_response).to be_bad_request
      get '/secret', role: 'user'
      expect(last_response).to be_ok
    end

    context 'when a superclass declaration reads the configuration' do
      let(:parent) do
        Class.new(described_class) do
          http_basic(realm: configuration[:realm]) { |_user, _password| true }
        end
      end

      it 'asks an API that subclasses it for credentials' do
        api = Class.new(parent) { get('/secret') { 'secret' } }
        api.configure { |config| config[:realm] = 'Subclass' }

        response = Rack::MockRequest.new(api).get('/secret')
        expect(response).to be_unauthorized
        expect(response.headers['www-authenticate']).to eq 'Basic realm="Subclass"'
      end

      it 'asks an API that subclasses a subclass of it for credentials' do
        api = Class.new(Class.new(parent)) { get('/secret') { 'secret' } }

        expect(Rack::MockRequest.new(api).get('/secret')).to be_unauthorized
      end

      it 'asks a mounted API that subclasses it for credentials, with the configuration of the mount' do
        api = Class.new(parent) { get('/secret') { 'secret' } }
        subject.mount api, with: { realm: 'Mounted' }

        get '/secret'
        expect(last_response).to have_attributes(status: 401, headers: include('www-authenticate' => 'Basic realm="Mounted"'))
      end

      it 'asks an API that subclassed it before the declaration for credentials' do
        open_parent = Class.new(described_class)
        api = Class.new(open_parent) { get('/secret') { 'secret' } }
        open_parent.http_basic(realm: open_parent.configuration[:realm]) { |_user, _password| true }

        expect(Rack::MockRequest.new(api).get('/secret')).to be_unauthorized
      end

      it 'runs it once for an API mounted in one that subclasses it too' do
        runs = 0
        counting = Class.new(described_class) do
          mounted { before { runs += 1 } }
        end
        api = Class.new(counting) { get('/counted') { 'counted' } }
        root = Class.new(counting) { mount api }

        expect(Rack::MockRequest.new(root).get('/counted').body).to eq 'counted'
        expect(runs).to eq 1
      end

      it 'answers a route an API that subclasses it declares on the path of one its mounted block declares' do
        shadowing = Class.new(described_class) do
          mounted { get('/secret') { 'superclass' } }
        end
        api = Class.new(shadowing) { get('/secret') { 'subclass' } }

        expect(Rack::MockRequest.new(api).get('/secret').body).to eq 'subclass'
      end

      it 'does not give an API that subclasses it the routes its mounted block declares' do
        internal = Class.new(described_class) do
          mounted { get('/internal') { 'internal' } }
        end
        api = Class.new(internal) { get('/public') { 'public' } }
        subject.mount api

        get '/internal'
        expect(last_response).to be_not_found
        get '/public'
        expect(last_response.body).to eq 'public'
      end
    end

    context 'when a mounted or given block is declared in a namespace' do
      it 'asks for the credentials of an http_basic declared in a mounted block' do
        subject.namespace(:admin) do
          mounted { http_basic { |_user, _password| true } }
          get('/secret') { 'secret' }
        end

        get '/admin/secret'
        expect(last_response).to be_unauthorized
      end

      it 'asks for the credentials of an http_basic declared in a given block with a literal condition' do
        subject.namespace(:admin) do
          given(true) { http_basic { |_user, _password| true } }
          get('/secret') { 'secret' }
        end

        get '/admin/secret'
        expect(last_response).to be_unauthorized
      end

      it 'asks for the credentials of an http_basic declared in a given block read from a configuration set first' do
        subject.configure { |config| config[:secure] = true }
        subject.namespace(:admin) do
          given(configuration[:secure]) { http_basic { |_user, _password| true } }
          get('/secret') { 'secret' }
        end

        get '/admin/secret'
        expect(last_response).to be_unauthorized
      end
    end

    context 'when the configuration is set without a block' do
      before do
        subject.params { requires :role, values: configuration[:roles] }
        subject.get('/secret') { 'secret' }
      end

      it 'applies the values a params block read from configure before it was set' do
        subject.configure[:roles] = %w[user]

        get '/secret', role: 'admin'
        expect(last_response).to be_bad_request
      end

      it 'applies the values a params block read from configuration before it was set' do
        subject.configuration[:roles] = %w[user]

        get '/secret', role: 'admin'
        expect(last_response).to be_bad_request
      end

      it 'applies the values set after change!' do
        subject.change!
        subject.configuration[:roles] = %w[user]

        get '/secret', role: 'admin'
        expect(last_response).to be_bad_request
      end
    end
  end

  context 'catch-all' do
    before do
      api1 = Class.new(described_class)
      api1.version 'v1', using: :path
      api1.get 'hello' do
        'v1'
      end
      api2 = Class.new(described_class)
      api2.version 'v2', using: :path
      api2.get 'hello' do
        'v2'
      end
      subject.mount api1
      subject.mount api2
    end

    [true, false].each do |anchor|
      it "anchor=#{anchor}" do
        subject.route(:any, '*path', anchor:) do
          error!("Unrecognized request path: #{params[:path]} - #{env[Rack::PATH_INFO]}#{env[Rack::SCRIPT_NAME]}", 404)
        end
        get '/v1/hello'
        expect(last_response).to have_attributes(status: 200, body: 'v1')
        get '/v2/hello'
        expect(last_response).to have_attributes(status: 200, body: 'v2')
        options '/v2/hello'
        expect(last_response).to have_attributes(status: 204, body: be_blank)
        head '/v2/hello'
        expect(last_response).to have_attributes(status: 200, body: be_blank)
        get '/foobar'
        expect(last_response).to have_attributes(status: 404, body: 'Unrecognized request path: foobar - /foobar')
      end
    end
  end

  context 'cascading' do
    context 'via version' do
      it 'cascades' do
        subject.version 'v1', using: :path, cascade: true
        get '/v1/hello'
        expect(last_response).to have_attributes(status: 404, headers: include('X-Cascade' => 'pass'))
      end

      it 'does not cascade' do
        subject.version 'v2', using: :path, cascade: false
        get '/v2/hello'
        expect(last_response).to be_not_found
        expect(last_response.headers['X-Cascade']).to be_nil
      end
    end

    context 'via endpoint' do
      it 'cascades' do
        subject.cascade true
        get '/hello'
        expect(last_response).to have_attributes(status: 404, headers: include('X-Cascade' => 'pass'))
      end

      it 'does not cascade' do
        subject.cascade false
        get '/hello'
        expect(last_response).to be_not_found
        expect(last_response.headers['X-Cascade']).to be_nil
      end
    end
  end

  context 'with json default_error_formatter' do
    it 'returns json error' do
      subject.content_type :json, 'application/json'
      subject.default_error_formatter :json
      subject.get '/something' do
        'foo'
      end
      get '/something'
      expect(last_response).to have_attributes(status: 406, content_type: 'application/json', parse_json_body: { 'error' => "The requested format 'txt' is not supported." })
    end
  end

  context 'with unsafe HTML format specified' do
    it 'escapes the HTML' do
      subject.content_type :json, 'application/json'
      subject.get '/something' do
        'foo'
      end
      get '/something?format=<script>blah</script>'
      expect(last_response).to have_attributes(status: 406, body: eq(Rack::Utils.escape_html("The requested format '<script>blah</script>' is not supported.")))
    end
  end

  context 'when an HTML error content-type carries a charset parameter' do
    it 'still escapes the reflected message' do
      subject.content_type :html, 'text/html; charset=utf-8'
      subject.format :html
      subject.formatter :html, ->(object, _env) { object.to_s }
      subject.rescue_from(:all) { |e| error!(e.message, 400) }
      subject.get('/echo') { raise params[:q] }
      get '/echo', q: '<script>alert(1)</script>'
      expect(last_response).to have_attributes(status: 400, body: eq(Rack::Utils.escape_html('<script>alert(1)</script>')))
    end

    it 'escapes when the charset content-type is set by error! rather than registered' do
      subject.format :json
      subject.rescue_from(:all) { |e| error!(e.message, 400, 'Content-Type' => 'text/html; charset=utf-8') }
      subject.get('/echo') { raise params[:q] }
      get '/echo', q: '<script>alert(1)</script>'
      expect(last_response).to have_attributes(status: 400, headers: include('content-type' => 'text/html; charset=utf-8'), body: include('&lt;script&gt;'))
      expect(last_response.body).not_to include('<script>')
    end

    it 'escapes regardless of the media type casing' do
      subject.format :json
      subject.rescue_from(:all) { |e| error!(e.message, 400, 'Content-Type' => 'Text/HTML; charset=utf-8') }
      subject.get('/echo') { raise params[:q] }
      get '/echo', q: '<script>alert(1)</script>'
      expect(last_response).to have_attributes(status: 400, body: include('&lt;script&gt;'))
      expect(last_response.body).not_to include('<script>')
    end
  end

  context 'with non-UTF-8 characters in specified format' do
    it 'converts the characters' do
      subject.format :json
      subject.content_type :json, 'application/json'
      subject.get '/something' do
        'foo'
      end
      get '/something?format=%0A%0B%BF'
      message = "The requested format '\n\u000b\357\277\275' is not supported."
      expect(last_response).to have_attributes(status: 406, parse_json_body: { 'error' => message })
    end
  end

  context 'body' do
    context 'false' do
      before do
        subject.get '/blank' do
          body false
        end
      end

      it 'returns blank body' do
        get '/blank'
        expect(last_response).to have_attributes(status: 204, body: be_blank)
      end
    end

    context 'plain text' do
      before do
        subject.get '/text' do
          content_type 'text/plain'
          body 'Hello World'
          'ignored'
        end
      end

      it 'returns blank body' do
        get '/text'
        expect(last_response).to have_attributes(status: 200, body: 'Hello World')
      end
    end
  end

  describe 'normal class methods' do
    subject(:grape_api) { Class.new(described_class) }

    before do
      stub_const('MyAPI', grape_api)
    end

    it 'can find the appropiate name' do
      expect(grape_api.name).to eq 'MyAPI'
    end

    it 'is equal to itself' do
      expect(grape_api.itself).to eq grape_api
      expect(grape_api).to eq MyAPI
      expect(grape_api).to eql MyAPI
    end
  end

  describe '.inherited' do
    context 'overriding within class' do
      let(:root_api) do
        Class.new(described_class) do
          @bar = 'Hello, world'

          def self.inherited(child_api)
            super
            child_api.instance_variable_set(:@foo, @bar.dup)
          end
        end
      end

      let(:child_api) { Class.new(root_api) }

      it 'allows overriding the hook' do
        expect(child_api.instance_variable_get(:@foo)).to eq('Hello, world')
      end
    end

    it 'does not override methods inherited from Class' do
      Class.define_method(:test_method) { nil }
      subclass = Class.new(described_class)
      expect(subclass).not_to receive(:add_setup)
      subclass.test_method
    ensure
      Class.remove_method(:test_method)
    end

    context 'overriding via composition' do
      let(:inherited) do
        Module.new do
          def inherited(api)
            super
            api.instance_variable_set(:@foo, instance_variable_get(:@bar).dup)
          end
        end
      end

      let(:root_api) do
        context = self

        Class.new(described_class) do
          @bar = 'Hello, world'
          extend context.inherited
        end
      end

      let(:child_api) { Class.new(root_api) }

      it 'allows overriding the hook' do
        expect(child_api.instance_variable_get(:@foo)).to eq('Hello, world')
      end
    end
  end

  describe 'const_missing' do
    subject(:grape_api) { Class.new(described_class) }

    let(:mounted) do
      Class.new(described_class) do
        get '/missing' do
          SomeRandomConstant
        end
      end
    end

    before { subject.mount mounted => '/const' }

    it 'raises an error' do
      expect { get '/const/missing' }.to raise_error(NameError).with_message(/SomeRandomConstant/)
    end
  end

  describe 'custom route helpers on nested APIs' do
    subject(:grape_api) do
      Class.new(described_class) do
        version 'v1', using: :path
      end
    end

    let(:shared_api_module) do
      Module.new do
        # rubocop:disable Style/ExplicitBlockArgument -- because
        # this causes the underlying issue in this form
        def uniqe_id_route
          params do
            use :unique_id
          end
          route_param(:id) do
            yield
          end
        end
        # rubocop:enable Style/ExplicitBlockArgument
      end
    end
    let(:shared_api_definitions) do
      Module.new do
        extend ActiveSupport::Concern

        included do
          helpers do
            params :unique_id do
              requires :id, type: String,
                            allow_blank: false,
                            regexp: /\d+-\d+/
            end
          end
        end
      end
    end
    let(:orders_root) do
      shared = shared_api_definitions
      find = orders_find_endpoint
      Class.new(described_class) do
        include shared

        namespace(:orders) do
          mount find
        end
      end
    end
    let(:orders_find_endpoint) do
      shared = shared_api_definitions
      Class.new(described_class) do
        include shared

        uniqe_id_route do
          desc 'Fetch a single order' do
            detail 'While specifying the order id on the route'
          end
          get { params[:id] }
        end
      end
    end

    before do
      Grape::API::Instance.extend(shared_api_module)
      subject.mount orders_root
    end

    it 'returns an error when the id is bad' do
      get '/v1/orders/abc'
      expect(last_response.body).to eq('id is invalid')
    end

    it 'returns the given id when it is valid' do
      get '/v1/orders/1-2'
      expect(last_response.body).to eq('1-2')
    end
  end

  context 'instance variables' do
    context 'when setting instance variables in a before validation' do
      subject do
        Class.new(described_class) do
          before { @my_var = 'wadus' }

          get('/') { { my_var: @my_var }.to_json }
        end
      end

      it 'is accessible inside the endpoint' do
        get '/'
        expect(last_response.parse_json_body).to eq({ 'my_var' => 'wadus' })
      end
    end

    context 'when setting instance variables inside the endpoint code' do
      subject do
        Class.new(described_class) do
          rescue_from(:all) { error!({ my_var: @my_var }, 400) }

          get('/raises') do
            @my_var = 'wadus'
            raise
          end

          get('/first') do
            @my_var = 'wadus'
            { my_var: @my_var }.to_json
          end

          get('/second') { { my_var: @my_var }.to_json }
        end
      end

      it 'is accessible inside the rescue_from handler' do
        get '/raises'
        expect(last_response).to have_attributes(status: 400, parse_json_body: { 'my_var' => 'wadus' })
      end

      it 'is NOT available in other endpoints of the same api' do
        get '/first'
        expect(last_response.parse_json_body).to eq({ 'my_var' => 'wadus' })
        get '/second'
        expect(last_response.parse_json_body).to eq({ 'my_var' => nil })
      end
    end

    context 'when set type to a route_param' do
      context 'and the param does not match' do
        it 'returns a 404 response' do
          subject.namespace :books do
            route_param :id, type: Integer do
              get do
                params[:id]
              end
            end
          end

          get '/books/other'
          expect(last_response).to be_not_found
        end
      end
    end
  end

  context 'rescue_from context' do
    subject { last_response }

    let(:api) do
      Class.new(described_class) do
        rescue_from :all do
          error!(context.env, 400)
        end
        get { raise ArgumentError, 'oops' }
      end
    end

    let(:app) { api }

    before { get '/' }

    it { is_expected.to be_bad_request }
  end

  describe '.build_with' do
    let(:app) do
      Class.new(described_class) do
        build_with :unknown
        params do
          requires :a_param, type: Integer
        end
        get
      end
    end

    before do
      get '/'
    end

    it 'raises an UnknownParamsBuilder error' do
      expect(last_response).to have_attributes(status: 500, body: 'unknown params_builder: unknown')
    end
  end

  describe '.lint!' do
    let(:app) do
      Class.new(described_class) do
        lint!
        get '/' do
          status 42
        end
      end
    end

    around do |example|
      lint = Grape.config.lint
      Grape.config.lint = false
      example.run
    ensure
      Grape.config.lint = lint
    end

    it 'raises a Rack::Lint error' do
      # Status must be an Integer >= 100
      expect { get '/' }.to raise_error(Rack::Lint::LintError)
    end

    # A path nothing matches is answered by the router itself. Rack::Lint
    # checks the request as well as the response, and a PATH_INFO without its
    # leading slash is one the router still routes.
    it 'raises a Rack::Lint error for a request to a path nothing matches' do
      env = Rack::MockRequest.env_for('/')
      env[Rack::PATH_INFO] = 'nothing'
      expect { app.call(env) }.to raise_error(Rack::Lint::LintError)
    end

    it 'answers HEAD to a path nothing matches' do
      head '/nothing'
      expect(last_response.status).to eq(404)
    end

    context 'with a Rack app mounted' do
      let(:app) do
        Class.new(described_class) do
          lint!
          mount ->(_env) { [42, {}, ['mounted']] } => '/rack'
        end
      end

      # The router calls a mounted Rack app directly, through no endpoint's
      # stack.
      it 'raises a Rack::Lint error' do
        expect { get '/rack' }.to raise_error(Rack::Lint::LintError)
      end
    end

    context 'with a Grape API mounted' do
      let(:app) do
        mounted = Class.new(described_class) do
          get('/bad') { status 42 }
        end
        Class.new(described_class) do
          lint!
          mount mounted => '/mounted'
        end
      end

      it 'raises a Rack::Lint error for an endpoint of the mounted API' do
        expect { get '/mounted/bad' }.to raise_error(Rack::Lint::LintError)
      end
    end
  end

  describe '.cascade' do
    subject { api.cascade }

    context 'when not set' do
      let(:api) { Class.new(described_class) }

      it { is_expected.to be(true) }
    end

    context 'when set to true' do
      let(:api) do
        Class.new(Grape::API) do
          cascade true
        end
      end

      it { is_expected.to be(true) }
    end

    # Regression: the getter returned whether cascade had been set at all
    # (!value.nil?), so `cascade false` still read back as true — contradicting
    # the runtime cascading behavior, which was correctly disabled.
    context 'when set to false' do
      let(:api) do
        Class.new(Grape::API) do
          cascade false
        end
      end

      it { is_expected.to be(false) }
    end

    context 'when a version is declared with cascade: false' do
      let(:api) do
        Class.new(Grape::API) do
          version 'v1', using: :path, cascade: false
        end
      end

      it { is_expected.to be(false) }
    end

    context 'when set after a version declared with cascade: false' do
      let(:api) do
        Class.new(Grape::API) do
          version 'v1', using: :path, cascade: false
          cascade true
        end
      end

      it { is_expected.to be(true) }
    end
  end
end
