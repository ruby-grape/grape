# frozen_string_literal: true

describe Grape::ErrorFormatter::Base do
  describe '.format_structured_message' do
    it 'raises NotImplementedError' do
      expect { described_class.format_structured_message({}) }.to raise_error(NotImplementedError)
    end
  end

  describe 'presenting an error' do
    # Stands in for an entity that declares `root 'errors', 'error'`: it is
    # represented by a Hash wrapping it rather than by the entity itself.
    let(:rooted_presenter) do
      Class.new do
        def self.represent(object, **)
          object.is_a?(Array) ? { errors: object.map { |o| new(o) } } : { error: new(object) }
        end

        def initialize(object)
          @object = object
        end

        def serializable_hash
          { code: @object[:code] }
        end
      end
    end

    let(:entity) do
      Class.new do
        def self.represent(object, **) = new(object)

        def initialize(object)
          @object = object
        end

        def serializable_hash
          { code: @object[:code] }
        end
      end
    end

    def app_with(format = nil, &block)
      Class.new(Grape::API) do
        format format if format
        instance_exec(&block)
      end
    end

    context 'with a presenter that has a root' do
      let(:app) do
        presenter = rooted_presenter
        app_with(api_format) do
          get('/single') { error!({ code: 408, with: presenter }, 408) }

          desc 'd', failure: [[408, 'Request Timeout', presenter]]
          get('/collection') { error!([{ code: 1 }, { code: 2 }], 408) }
        end
      end

      context 'with format :json' do
        let(:api_format) { :json }

        it 'presents the error under the root' do
          get '/single'
          expect(last_response.status).to eq(408)
          expect(last_response.body).to eq({ error: { code: 408 } }.to_json)
        end

        it 'presents a collection under the plural root' do
          get '/collection'
          expect(last_response.status).to eq(408)
          expect(last_response.body).to eq({ errors: [{ code: 1 }, { code: 2 }] }.to_json)
        end
      end

      context 'with format :xml' do
        let(:api_format) { :xml }

        it 'nests the root in the error element' do
          get '/single'
          expect(last_response.status).to eq(408)
          expect(Hash.from_xml(last_response.body)).to eq('error' => { 'error' => { 'code' => 408 } })
        end
      end

      context 'with format :txt' do
        let(:api_format) { :txt }

        it 'renders the error as JSON' do
          get '/single'
          expect(last_response.status).to eq(408)
          expect(last_response.body).to eq({ error: { code: 408 } }.to_json)
        end
      end
    end

    context 'with Grape::Presenters::Presenter' do
      let(:app) do
        app_with(:json) { get('/') { error!({ code: 408, with: Grape::Presenters::Presenter }, 408) } }
      end

      it 'presents the error as it is' do
        get '/'
        expect(last_response.status).to eq(408)
        expect(last_response.body).to eq({ code: 408 }.to_json)
      end
    end

    context 'with a custom error formatter that has its own serialize' do
      let(:app) do
        presenter = entity
        formatter = Class.new(described_class) do
          class << self
            def format_structured_message(message) = serialize(message)

            private

            def serialize(message) = "custom:#{Grape::Json.dump(message)}"
          end
        end
        app_with(:json) do
          error_formatter :json, formatter
          get('/') { error!({ code: 408, with: presenter }, 408) }
        end
      end

      it 'calls it with the formatted message' do
        get '/'
        expect(last_response.status).to eq(408)
        expect(last_response.body).to eq('custom:{"code":408}')
      end
    end

    context 'with a presenter that represents the error as something else' do
      let(:app) do
        nil_presenter = Class.new { def self.represent(_object, **) = nil }
        presenter = entity
        app_with(:json) do
          get('/nil') { error!({ code: 408, with: nil_presenter }, 408) }

          desc 'd', failure: [[408, 'Request Timeout', presenter]]
          get('/collection') { error!([{ code: 1 }, { code: 2 }], 408) }
        end
      end

      it 'fails to render a nil representation' do
        get '/nil'
        expect(last_response.status).to eq(500)
        expect(last_request.env[Grape::Env::GRAPE_EXCEPTION]).to be_a(TypeError)
      end

      it 'fails to render a collection without a root' do
        get '/collection'
        expect(last_response.status).to eq(500)
        expect(last_request.env[Grape::Env::GRAPE_EXCEPTION]).to be_a(TypeError)
      end
    end
  end
end
