# frozen_string_literal: true

describe Grape::Validations::Validators::OneofValidator do
  describe 'definition-time validation' do
    it 'raises when type: Hash is missing' do
      expect do
        Class.new(Grape::API) do
          params do
            requires :value, oneof: [proc { requires :a, type: Integer }]
          end
          post('/')
        end
      end.to raise_error(ArgumentError, /requires type: Hash/)
    end

    it 'raises when oneof is not an array' do
      expect do
        Class.new(Grape::API) do
          params do
            requires :value, type: Hash, oneof: proc { requires :a }
          end
          post('/')
        end
      end.to raise_error(ArgumentError, /non-empty Array of blocks/)
    end

    it 'raises when oneof is empty' do
      expect do
        Class.new(Grape::API) do
          params do
            requires :value, type: Hash, oneof: []
          end
          post('/')
        end
      end.to raise_error(ArgumentError, /non-empty Array of blocks/)
    end

    it 'raises when a variant is not a Proc' do
      expect do
        Class.new(Grape::API) do
          params do
            requires :value, type: Hash, oneof: ['not a proc']
          end
          post('/')
        end
      end.to raise_error(ArgumentError, /each variant must be a Proc/)
    end

    it 'raises that a variant is not a Proc when it is nil' do
      expect do
        Class.new(Grape::API) do
          params do
            requires :value, type: Hash, oneof: [nil]
          end
          post('/')
        end
      end.to raise_error(ArgumentError, /each variant must be a Proc/)
    end
  end

  describe 'request-time validation with two flat variants' do
    let(:app) do
      Class.new(Grape::API) do
        format :json
        params do
          requires :value, type: Hash, oneof: [
            proc { requires :fixed_price, type: Float },
            proc do
              requires :time_unit, type: String
              requires :rate, type: Float
            end
          ]
        end
        post('/pricing') { params[:value] }
      end
    end

    it 'matches the first variant' do
      post '/pricing', { value: { fixed_price: 100.0 } }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response).to have_attributes(status: 201, parse_json_body: { 'fixed_price' => 100.0 })
    end

    it 'matches the second variant' do
      post '/pricing', { value: { time_unit: 'hour', rate: 50.0 } }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response).to have_attributes(status: 201, parse_json_body: { 'time_unit' => 'hour', 'rate' => 50.0 })
    end

    it 'coerces values inside the winning variant' do
      post '/pricing', { value: { fixed_price: '150.5' } }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response).to have_attributes(status: 201, parse_json_body: { 'fixed_price' => 150.5 })
    end

    it 'rejects values that do not match any variant' do
      post '/pricing', { value: { time_unit: 'hour', rate: 'not-a-number' } }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response).to have_attributes(status: 400, parse_json_body: include('error' => include('does not match any of the allowed schemas')))
    end

    it 'rejects values with no matching keys' do
      post '/pricing', { value: { something_else: 1 } }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response).to have_attributes(status: 400, parse_json_body: include('error' => include('does not match any of the allowed schemas')))
    end

    it 'rejects when the value key is missing entirely' do
      post '/pricing', '{}', 'CONTENT_TYPE' => 'application/json'
      expect(last_response).to have_attributes(status: 400, parse_json_body: include('error' => 'value is missing'))
    end
  end

  describe 'optional :value' do
    let(:app) do
      Class.new(Grape::API) do
        format :json
        params do
          optional :value, type: Hash, oneof: [
            proc { requires :a, type: Integer }
          ]
        end
        post('/') { { value: params[:value] } }
      end
    end

    it 'accepts a missing value' do
      post '/', '{}', 'CONTENT_TYPE' => 'application/json'
      expect(last_response.status).to eq(201)
    end

    it 'accepts an explicit null' do
      post '/', { value: nil }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response).to have_attributes(status: 201, parse_json_body: { 'value' => nil })
    end

    it 'still validates when the value is provided' do
      post '/', { value: { a: 'oops' } }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response.status).to eq(400)
    end
  end

  describe 'full DSL inside a variant' do
    let(:app) do
      Class.new(Grape::API) do
        format :json
        params do
          requires :value, type: Hash, oneof: [
            proc { requires :state, type: Symbol, values: %i[active inactive] },
            proc { requires :name, type: String, regexp: /\A[a-z]+\z/ }
          ]
        end
        post('/') { params[:value] }
      end
    end

    it 'enforces values: inside a variant' do
      post '/', { value: { state: 'unknown' } }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response.status).to eq(400)
    end

    it 'accepts a value that matches the values: constraint' do
      post '/', { value: { state: 'active' } }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response.status).to eq(201)
    end

    it 'falls through to the second variant when the first fails' do
      post '/', { value: { name: 'alice' } }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response.status).to eq(201)
    end

    it 'enforces regexp: inside a variant' do
      post '/', { value: { name: 'NoCaps' } }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response.status).to eq(400)
    end
  end

  describe 'configuration inside a variant' do
    let(:api) do
      Class.new(Grape::API) do
        format :json
        params do
          requires :pet, type: Hash, oneof: [
            proc { requires :bark, type: String, values: configuration[:barks] },
            proc do
              requires :tail, type: Hash, oneof: [
                proc { requires :wag, type: String, values: configuration[:wags] }
              ]
            end
          ]
        end
        post('/') { params[:pet] }
      end
    end

    def post_pet(pet)
      post '/', { pet: }.to_json, 'CONTENT_TYPE' => 'application/json'
      last_response.status
    end

    context 'when the API is configured' do
      let(:app) do
        api.configure do |config|
          config[:barks] = %w[woof]
          config[:wags] = %w[left]
        end
      end

      it 'reads it in a variant' do
        expect([post_pet(bark: 'woof'), post_pet(bark: 'meow')]).to eq [201, 400]
      end

      it 'reads it in a variant nested in a variant' do
        expect([post_pet(tail: { wag: 'left' }), post_pet(tail: { wag: 'right' })]).to eq [201, 400]
      end
    end

    context 'when the API is mounted with: a configuration' do
      let(:app) do
        mounted = api
        Class.new(Grape::API) { mount mounted, with: { barks: %w[yip], wags: %w[right] } }
      end

      it 'reads the configuration of the mount in a variant' do
        expect([post_pet(bark: 'yip'), post_pet(bark: 'woof'), post_pet(tail: { wag: 'right' })]).to eq [201, 400, 201]
      end
    end
  end

  describe 'nested hash inside a variant' do
    let(:app) do
      Class.new(Grape::API) do
        format :json
        params do
          requires :options, type: Hash, oneof: [
            proc do
              requires :form, type: Hash do
                requires :colour, type: String
                optional :size, type: Integer
              end
            end,
            proc do
              requires :api, type: Hash do
                requires :authenticated, type: Grape::API::Boolean
              end
            end
          ]
        end
        post('/') { params[:options] }
      end
    end

    it 'matches a deeply nested first variant' do
      post '/', { options: { form: { colour: 'red', size: 12 } } }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response).to have_attributes(status: 201, parse_json_body: { 'form' => { 'colour' => 'red', 'size' => 12 } })
    end

    it 'matches a deeply nested second variant' do
      post '/', { options: { api: { authenticated: 'true' } } }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response).to have_attributes(status: 201, parse_json_body: { 'api' => { 'authenticated' => true } })
    end

    it 'rejects when a required nested field is missing' do
      post '/', { options: { form: {} } }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response.status).to eq(400)
    end
  end

  describe 'a non-hash element inside an Array scope' do
    let(:app) do
      Class.new(Grape::API) do
        format :json
        params do
          requires :items, type: Array do
            requires :value, type: Hash, oneof: [proc { requires :x, type: Integer }]
          end
        end
        post('/items') { 'ok' }
      end
    end

    it 'responds with a validation error instead of raising a TypeError' do
      post '/items', { items: ['str'] }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response).to have_attributes(status: 400, parse_json_body: include('error' => 'items[0] is invalid, items[0][value] is missing'))
    end
  end

  describe 'an optional Array scope inside a variant' do
    let(:app) do
      Class.new(Grape::API) do
        format :json
        params do
          requires :value, type: Hash, oneof: [
            proc do
              optional :items, type: Array do
                requires :k
              end
            end
          ]
        end
        post('/') { 'ok' }
      end
    end

    it 'passes over the Array when its elements are all empty' do
      post '/', { value: { items: [{}, {}] } }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response.status).to eq(201)
    end

    it 'does not match when an empty element is sent with others' do
      post '/', { value: { items: [{}, { k: 1 }] } }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response).to have_attributes(status: 400, parse_json_body: include('error' => 'value does not match any of the allowed schemas'))
    end
  end

  describe 'a variant that fails after changing the value' do
    let(:app) do
      Class.new(Grape::API) do
        format :json

        params do
          requires :value, type: Hash, oneof: [
            proc do
              requires :nested, type: Hash do
                requires :code, type: Integer
                requires :other, type: Integer
              end
            end,
            proc do
              requires :nested, type: Hash do
                requires :code, type: String
              end
            end
          ]
        end
        post('/hash') { { code: params[:value][:nested][:code] } }

        params do
          requires :value, type: Hash, oneof: [
            proc do
              requires :list, type: Array do
                requires :code, type: Integer
                requires :other, type: Integer
              end
            end,
            proc do
              requires :list, type: Array do
                requires :code, type: String
              end
            end
          ]
        end
        post('/array') { { code: params[:value][:list].first[:code] } }

        params do
          requires :value, type: Hash, oneof: [
            proc do
              requires :nested, type: Hash do
                optional :color, default: 'red'
                requires :other, type: Integer
              end
            end,
            proc do
              requires :nested, type: Hash do
                requires :code, type: String
                optional :color
              end
            end
          ]
        end
        post('/default') { { color: params[:value][:nested][:color] } }
      end
    end

    it 'does not pass its coercion of a nested Hash on to the next variant' do
      post '/hash', { value: { nested: { code: '007' } } }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response).to have_attributes(status: 201, parse_json_body: { 'code' => '007' })
    end

    it 'does not pass its coercion of an Array element on to the next variant' do
      post '/array', { value: { list: [{ code: '007' }] } }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response).to have_attributes(status: 201, parse_json_body: { 'code' => '007' })
    end

    it 'does not pass its nested default on to the next variant' do
      post '/default', { value: { nested: { code: 'x' } } }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response).to have_attributes(status: 201, parse_json_body: { 'color' => nil })
    end
  end

  describe 'a File inside a variant' do
    let(:app) do
      Class.new(Grape::API) do
        format :json
        params do
          requires :value, type: Hash, oneof: [proc { requires :upload, type: File }]
        end
        post('/') { { content: params[:value][:upload][:tempfile].read } }
      end
    end

    it 'accepts an uploaded file and leaves it readable' do
      post '/', value: { upload: Rack::Test::UploadedFile.new(__FILE__, 'text/plain') }
      expect(last_response).to have_attributes(status: 201, parse_json_body: eq('content' => File.read(__FILE__)))
    end
  end
end
