# frozen_string_literal: true

require 'open3'

describe Grape::Formatter::Xml do
  describe '.renders?' do
    # Loaded for real, so that the constant a context hides comes back after
    # it. A miss is remembered for the life of the process, so it is
    # forgotten after each example, or it would answer the next one.
    before { require 'builder' }

    after do
      described_class.remove_instance_variable(:@builder_missing) if described_class.instance_variable_defined?(:@builder_missing)
    end

    it 'is true when the builder gem is loaded' do
      expect(described_class.renders?).to be(true)
    end

    context 'when the builder gem is not loaded yet' do
      before { hide_const('Builder::XmlMarkup') }

      it 'loads it and is true' do
        expect(described_class).to receive(:require).with('builder')

        expect(described_class.renders?).to be(true)
      end

      context 'when it cannot be loaded' do
        before { allow(described_class).to receive(:require).with('builder').and_raise(LoadError) }

        it 'is false' do
          expect(described_class.renders?).to be(false)
        end

        it 'stays false on the next call, which answers from the remembered miss' do
          described_class.renders?

          expect(described_class.renders?).to be(false)
        end
      end
    end
  end

  # The suite loads other gems that can provide ActiveSupport's conversions
  # and changes both the XML defaults and the deprecator's behavior.
  def run_alone(script)
    output, status = Open3.capture2e(RbConfig.ruby, '-I', File.expand_path('../../../lib', __dir__), '-rbundler/setup', '-rgrape', '-e', script)
    expect(status).to be_success, output
    JSON.parse(output.lines.last)
  end

  it 'keeps ActiveSupport conversions available to non-Rails APIs before any XML API compiles' do
    result = run_alone(<<~RUBY)
      api = Class.new(Grape::API) do
        namespace :query do
          format :json
          get { { a: 1 }.to_query }
        end
        namespace :feed do
          content_type :atom, 'application/atom+xml'
          formatter :atom, ->(object, _env) { object.to_xml(root: 'feed') }
          format :atom
          get { [{ a: 1 }] }
        end
      end
      client = Rack::MockRequest.new(api)
      query = client.get('/query')
      feed = client.get('/feed')
      puts JSON.dump(query: [query.status, JSON.parse(query.body)], feed: [feed.status, feed.content_type, feed.body])
    RUBY

    expect(result['query']).to eq([200, 'a=1'])
    expect(result['feed']).to match([200, 'application/atom+xml', include('<feed type="array">', '<a type="integer">1</a>')])
  end

  it 'warns once, naming the first API that relies on implicit XML outside a silenced block' do
    warnings = run_alone(<<~RUBY)
      warnings = []
      Grape.deprecator.behavior = ->(message, *) { warnings << message }
      Class.new(Grape::API) { format :json; get :json }.compile!
      Grape.deprecator.silence { Class.new(Grape::API) { get :silent }.compile! }
      class Orders < Grape::API
        get :orders
        get :summary
      end
      Orders.compile!
      Class.new(Grape::API) { get :other }.compile!
      puts JSON.dump(warnings)
    RUBY

    expect(warnings).to contain_exactly(a_string_including('Orders', 'Grape 5.0 drops XML from the default content types'))
  end

  it 'keeps raising for each API when the deprecation raises' do
    Grape.config.allow_undeclared_xml = true
    first = Class.new(Grape::API) { get :first }
    second = Class.new(Grape::API) { get :second }

    expect { first.compile! }.to raise_error(ActiveSupport::DeprecationException, /XML/)
    expect { second.compile! }.to raise_error(ActiveSupport::DeprecationException, /XML/)
  ensure
    Grape.config.allow_undeclared_xml = false
  end

  it 'renders XML for a format chosen at request time' do
    api = Class.new(Grape::API) do
      format :json
      get do
        env['api.format'] = :xml
        { a: 1 }
      end
    end
    response = Rack::MockRequest.new(api).get('/')

    expect(response).to have_attributes(status: 200, content_type: 'application/xml', body: include('<a type="integer">1</a>'))
  end

  it 'preserves the status of an error mapped to the XML error formatter' do
    api = Class.new(Grape::API) do
      content_type :atom, 'application/atom+xml'
      error_formatter :atom, Grape::ErrorFormatter::Xml
      format :atom
      get { error!({ m: 'nope' }, 401) }
    end
    response = Rack::MockRequest.new(api).get('/')

    expect(response).to have_attributes(status: 401, content_type: 'application/atom+xml', body: include('<m>nope</m>'))
  end

  it 'serves XML to an API that declares format :xml' do
    api = Class.new(Grape::API) do
      format :xml
      get('/') { { a: 1 } }
    end
    response = Rack::MockRequest.new(api).get('/')

    expect(response).to have_attributes(status: 200, content_type: 'application/xml')
  end

  it 'serves XML to an API that declares it and default_format :xml' do
    api = Class.new(Grape::API) do
      content_type :xml, 'application/xml'
      content_type :json, 'application/json'
      default_format :xml
      get('/') { { a: 1 } }
    end
    response = Rack::MockRequest.new(api).get('/')

    expect(response).to have_attributes(status: 200, content_type: 'application/xml')
  end

  describe 'an API that declares no content types' do
    include Rack::Test::Methods

    let(:browser_accept) { 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8' }
    let(:app) do
      Class.new(Grape::API) do
        get('/hash') { { a: 1 } }
        get('/denied') { error!('nope', 401) }
        post('/echo') { params.to_h }
      end
    end

    shared_examples 'an API that serves no XML' do
      it 'answers a browser in JSON' do
        get '/hash', nil, 'HTTP_ACCEPT' => browser_accept

        expect(last_response).to have_attributes(status: 200, content_type: 'application/json', parse_json_body: { 'a' => 1 })
      end

      it "answers axios's Accept header in JSON" do
        get '/hash', nil, 'HTTP_ACCEPT' => 'application/json, text/plain, */*'

        expect(last_response).to have_attributes(status: 200, content_type: 'application/json', parse_json_body: { 'a' => 1 })
      end

      it 'answers an error to a browser in JSON' do
        get '/denied', nil, 'HTTP_ACCEPT' => browser_accept

        expect(last_response).to have_attributes(status: 401, parse_json_body: { 'error' => 'nope' })
      end

      it 'answers an XML Accept header in the default format' do
        get '/hash', nil, 'HTTP_ACCEPT' => 'application/xml'

        expect(last_response).to have_attributes(status: 200, content_type: 'text/plain')
      end

      it 'answers an XML extension in the default format' do
        get '/hash.xml'

        expect(last_response).to have_attributes(status: 200, content_type: 'text/plain')
      end

      it 'answers an XML body with 415' do
        post '/echo', '<a>1</a>', 'CONTENT_TYPE' => 'application/xml'

        expect(last_response).to have_attributes(status: 415, body: "The provided content-type 'application/xml' is not supported.")
      end
    end

    it_behaves_like 'an API that serves no XML'

    it 'fails to compile with default_format :xml' do
      api = Class.new(Grape::API) do
        default_format :xml
        get('/') { { a: 1 } }
      end

      expect { api.compile! }.to raise_error(Grape::Exceptions::UndeclaredXml, /does not declare/)
    end

    context 'while Grape.config.allow_undeclared_xml is true', :allow_undeclared_xml do
      it 'answers a browser in XML' do
        get '/hash', nil, 'HTTP_ACCEPT' => browser_accept

        expect(last_response).to have_attributes(status: 200, content_type: 'application/xml')
      end

      context 'without the builder gem' do
        before { allow(described_class).to receive(:renders?).and_return(false) }

        it_behaves_like 'an API that serves no XML'

        it 'leaves XML to a formatter of its own' do
          api = Class.new(Grape::API) do
            formatter :xml, ->(object, _env) { "<s>#{object}</s>" }
            get('/') { 'x' }
          end
          response = Rack::MockRequest.new(api).get('/', 'HTTP_ACCEPT' => 'application/xml')

          expect(response.body).to eq('<s>x</s>')
        end

        it 'fails to compile with default_format :xml' do
          api = Class.new(Grape::API) do
            default_format :xml
            get('/') { 'x' }
          end

          expect { api.compile! }.to raise_error(Grape::Exceptions::MissingXmlBuilder, /gem 'builder'/)
        end
      end
    end
  end

  describe 'without the builder gem' do
    before { allow(described_class).to receive(:renders?).and_return(false) }

    it 'leaves XML to a formatter of its own' do
      api = Class.new(Grape::API) do
        content_type :xml, 'application/xml'
        formatter :xml, ->(object, _env) { "<s>#{object}</s>" }
        get('/') { 'x' }
      end
      response = Rack::MockRequest.new(api).get('/', 'HTTP_ACCEPT' => 'application/xml')

      expect(response.content_type).to eq('application/xml')
      expect(response.body).to eq('<s>x</s>')
    end

    {
      'format :xml' => proc { format :xml },
      'content_type :xml' => proc { content_type :xml, 'application/xml' }
    }.each do |declaration, declare|
      it "fails to compile an API that declares #{declaration}" do
        api = Class.new(Grape::API)
        api.instance_eval(&declare)
        api.get('/') { 'x' }

        expect { api.compile! }.to raise_error(Grape::Exceptions::MissingXmlBuilder, /gem 'builder'/)
      end
    end
  end
end
