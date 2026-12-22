# frozen_string_literal: true

describe Grape::API do
  let(:app) { api }

  def mounting(api) = Class.new(described_class) { mount api }

  # Grape defines its DSL methods on each API, so an override is a method
  # redefined, which Ruby warns about under -w. Grape's own warnings still show.
  around { |example| with_warnings(false) { example.run } }

  context 'when an API overrides a DSL method and calls super' do
    let(:api) do
      Class.new(described_class) do
        def self.get(path, **options, &block) = super("v1_#{path}", **options, &block)
        def self.before(name, value) = super() { header name, value }

        before 'X-Filter', 'ran'
        get(:first) { 'first' }
        get(:second) { 'second' }
      end
    end

    shared_examples 'an API with what the overrides declare' do
      it 'answers every route, through the filter' do
        %w[first second].each do |name|
          get "/v1_#{name}"
          expect(last_response).to have_attributes(status: 200, body: name, headers: include('X-Filter' => 'ran'))
        end
      end
    end

    it_behaves_like 'an API with what the overrides declare'

    context 'when mounted' do
      let(:app) { mounting(api) }

      it_behaves_like 'an API with what the overrides declare'
    end

    context 'when configured' do
      before { api.configure { |config| config[:key] = 'value' } }

      it_behaves_like 'an API with what the overrides declare'
    end

    context 'when mounted, with the override declaring the authentication' do
      let(:api) do
        Class.new(described_class) do
          def self.http_basic(&block) = super(realm: 'Admin', &block)

          http_basic { |_username, password| password == 'secret' }
          get(:first) { 'first' }
        end
      end
      let(:app) { mounting(api) }

      it 'asks for credentials' do
        get '/first'
        expect(last_response).to have_attributes(status: 401, headers: include('WWW-Authenticate' => 'Basic realm="Admin"'))
      end

      it 'answers with them' do
        basic_authorize 'alice', 'secret'
        get '/first'
        expect(last_response).to have_attributes(status: 200, body: 'first')
      end
    end

    context 'when mounted before it declares anything' do
      let(:api) do
        Class.new(described_class) do
          def self.get(path, **options, &block) = super("v1_#{path}", **options, &block)
        end
      end
      let(:app) { mounting(api) }

      before { app }

      it 'answers what the override declares later' do
        api.get(:late) { 'late' }
        get '/v1_late'
        expect(last_response).to have_attributes(status: 200, body: 'late')
      end
    end

    # Until 5.0 (see Grape::API::HiddenMethodsWarning).
    context 'when subclassed' do
      let(:subclass) { Class.new(api) { get(:third) { 'third' } } }

      around { |example| Grape.deprecator.silence { example.run } }

      it 'leaves the subclass the DSL method' do
        [subclass, mounting(subclass)].each do |served|
          expect(Rack::MockRequest.new(served).get('/third')).to have_attributes(status: 200, body: 'third')
        end
      end
    end
  end

  # An access control would be lost if either of them won over the DSL method,
  # which they do from 5.0 (see Grape::API::HiddenMethodsWarning).
  context 'when what an API builds on has a method named like a DSL method' do
    around { |example| Grape.deprecator.silence { example.run } }

    shared_examples 'an API that runs its filter' do
      it 'answers what the filter does, served directly and mounted' do
        api.before { error!('no', 401) }
        api.get(:first) { 'first' }
        [api, mounting(api)].each do |served|
          expect(Rack::MockRequest.new(served).get('/first')).to have_attributes(status: 401, body: 'no')
        end
      end
    end

    context 'with a module it extends' do
      let(:api) { Class.new(described_class) { extend(Module.new { def before(*) = nil }) } }

      it_behaves_like 'an API that runs its filter'
    end

    context 'with its superclass' do
      let(:api) { Class.new(Class.new(described_class) { def self.before(*) = nil }) }

      it_behaves_like 'an API that runs its filter'
    end
  end

  # What a gem that adds to the DSL does, when it is loaded after the API.
  context 'when Grape::API::Instance gains a method once the API is defined' do
    let(:instance) { Grape::API::Instance }
    let(:api) { Class.new(described_class) }
    let(:owner) { Module.new }
    # Its own in each example, so that none is answered by what another left.
    let(:declaration) { :"tag_responses_#{object_id}" }

    before do
      api
      owner.define_method(declaration) { after_validation { header 'X-Tag', 'tagged' } }
    end

    # An extended module cannot be taken out again, so it is emptied.
    after { owner.remove_method(declaration) }

    shared_examples 'a method that is recorded' do
      def declare_on(api)
        api.public_send(declaration)
        api.get(:first) { 'first' }
      end

      it 'declares on the API and its mounts' do
        declare_on(api)
        [api, mounting(api)].each do |served|
          expect(Rack::MockRequest.new(served).get('/first')).to have_attributes(status: 200, headers: include('X-Tag' => 'tagged'))
        end
      end

      it 'declares on an API configured later' do
        declare_on(api)
        api.configure { |config| config[:key] = 'value' }
        get '/first'
        expect(last_response).to have_attributes(status: 200, headers: include('X-Tag' => 'tagged'))
      end
    end

    context 'with a module it extends' do
      before { instance.extend(owner) }

      it_behaves_like 'a method that is recorded'
    end

    context 'with a module its singleton class includes' do
      before { instance.singleton_class.include(owner) }

      it_behaves_like 'a method that is recorded'
    end

    context 'with a module its singleton class prepends' do
      before { instance.singleton_class.prepend(owner) }

      it_behaves_like 'a method that is recorded'
    end

    context 'with a method defined on it' do
      let(:owner) { instance.singleton_class }

      it_behaves_like 'a method that is recorded'
    end

    context 'with a method added to a module it already extends' do
      let(:owner) { Grape::DSL::Routing }

      it_behaves_like 'a method that is recorded'
    end
  end

  it 'leaves a method nothing defines undefined' do
    expect { Class.new(described_class) { requries :id } }.to raise_error(NoMethodError, /requries/)
  end

  it 'answers nothing on Grape::API itself' do
    expect([*described_class]).to eq([described_class])
  end
end
