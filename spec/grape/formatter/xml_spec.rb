# frozen_string_literal: true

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

  describe 'without the builder gem' do
    include Rack::Test::Methods

    let(:browser_accept) { 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8' }

    before { allow(described_class).to receive(:renders?).and_return(false) }

    context 'when the API declares no content types' do
      let(:app) do
        Class.new(Grape::API) do
          get('/hash') { { a: 1 } }
          get('/denied') { error!('nope', 401) }
          post('/echo') { params.to_h }
        end
      end

      it 'answers a browser in a format it can render' do
        get '/hash', nil, 'HTTP_ACCEPT' => browser_accept

        expect(last_response).to have_attributes(status: 200, content_type: 'application/json', body: '{"a":1}')
      end

      it 'keeps the status of an error' do
        get '/denied', nil, 'HTTP_ACCEPT' => browser_accept

        expect(last_response).to have_attributes(status: 401, body: '{"error":"nope"}')
      end

      it 'answers an XML Accept header in the default format' do
        get '/hash', nil, 'HTTP_ACCEPT' => 'application/xml'

        expect(last_response).to have_attributes(status: 200, content_type: 'text/plain')
      end

      it 'answers an XML body with 415' do
        post '/echo', '<a>1</a>', 'CONTENT_TYPE' => 'application/xml'

        expect(last_response).to have_attributes(status: 415, body: "The provided content-type 'application/xml' is not supported.")
      end
    end

    it 'leaves XML to a formatter of its own' do
      api = Class.new(Grape::API) do
        formatter :xml, ->(object, _env) { "<s>#{object}</s>" }
        get('/') { 'x' }
      end
      response = Rack::MockRequest.new(api).get('/', 'HTTP_ACCEPT' => 'application/xml')

      expect(response.content_type).to eq('application/xml')
      expect(response.body).to eq('<s>x</s>')
    end

    {
      'format :xml' => proc { format :xml },
      'content_type :xml' => proc { content_type :xml, 'application/xml' },
      'default_format :xml' => proc { default_format :xml }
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
