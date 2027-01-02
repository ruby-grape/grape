# frozen_string_literal: true

describe Grape::Validations::Validators::RegexpValidator do
  describe '#bad encoding' do
    let(:app) do
      Class.new(Grape::API) do
        default_format :json

        params do
          requires :name, regexp: { value: /^[a-z]+$/ }
        end
        get '/bad_encoding'
      end
    end

    context 'when value as bad encoding' do
      it 'does not raise an error' do
        expect { get '/bad_encoding', name: "Hello \x80" }.not_to raise_error
      end
    end
  end

  describe '/' do
    let(:app) do
      Class.new(Grape::API) do
        default_format :json

        params do
          requires :name, regexp: /^[a-z]+$/
        end
        get
      end
    end

    context 'invalid input' do
      it 'refuses inapppopriate' do
        get '/', name: 'invalid name'
        expect(last_response).to have_attributes(status: 400, body: '{"error":"name is invalid"}')
      end

      it 'refuses empty' do
        get '/', name: ''
        expect(last_response).to have_attributes(status: 400, body: '{"error":"name is invalid"}')
      end
    end

    it 'accepts nil' do
      get '/', name: nil
      expect(last_response.status).to eq(200)
    end

    it 'accepts valid input' do
      get '/', name: 'bob'
      expect(last_response.status).to eq(200)
    end
  end

  describe '/regexp_with_array' do
    let(:app) do
      Class.new(Grape::API) do
        default_format :json

        params do
          requires :names, type: Array[String], regexp: /^[a-z]+$/
        end
        get 'regexp_with_array'
      end
    end

    it 'refuses inapppopriate items' do
      get '/regexp_with_array', names: ['invalid name', 'abc']
      expect(last_response).to have_attributes(status: 400, body: '{"error":"names is invalid"}')
    end

    it 'refuses empty items' do
      get '/regexp_with_array', names: ['', 'abc']
      expect(last_response).to have_attributes(status: 400, body: '{"error":"names is invalid"}')
    end

    it 'refuses nil items' do
      get '/regexp_with_array', names: [nil, 'abc']
      expect(last_response).to have_attributes(status: 400, body: '{"error":"names is invalid"}')
    end

    it 'accepts valid items' do
      get '/regexp_with_array', names: ['bob']
      expect(last_response.status).to eq(200)
    end

    it 'accepts nil instead of array' do
      get '/regexp_with_array', names: nil
      expect(last_response.status).to eq(200)
    end
  end

  describe '/nested_regexp_with_array' do
    let(:app) do
      Class.new(Grape::API) do
        default_format :json

        params do
          requires :people, type: Hash do
            requires :names, type: Array[String], regexp: /^[a-z]+$/
          end
        end
        get 'nested_regexp_with_array'
      end
    end

    it 'refuses inapppopriate' do
      get '/nested_regexp_with_array', people: 'invalid name'
      expect(last_response).to have_attributes(status: 400, body: '{"error":"people is invalid, people[names] is missing"}')
    end
  end

  describe '/custom_message' do
    let(:app) do
      Class.new(Grape::API) do
        default_format :json

        resources :custom_message do
          params do
            requires :name, regexp: { value: /^[a-z]+$/, message: 'format is invalid' }
          end
          get

          params do
            requires :names, type: { value: Array[String], message: 'can\'t be nil' }, regexp: { value: /^[a-z]+$/, message: 'format is invalid' }
          end
          get 'regexp_with_array'
        end
      end
    end

    context 'with invalid input' do
      it 'refuses inapppopriate' do
        get '/custom_message', name: 'invalid name'
        expect(last_response).to have_attributes(status: 400, body: '{"error":"name format is invalid"}')
      end

      it 'refuses empty' do
        get '/custom_message', name: ''
        expect(last_response).to have_attributes(status: 400, body: '{"error":"name format is invalid"}')
      end
    end

    it 'accepts nil' do
      get '/custom_message', name: nil
      expect(last_response.status).to eq(200)
    end

    it 'accepts valid input' do
      get '/custom_message', name: 'bob'
      expect(last_response.status).to eq(200)
    end

    context 'regexp with array' do
      it 'refuses inapppopriate items' do
        get '/custom_message/regexp_with_array', names: ['invalid name', 'abc']
        expect(last_response).to have_attributes(status: 400, body: '{"error":"names format is invalid"}')
      end

      it 'refuses empty items' do
        get '/custom_message/regexp_with_array', names: ['', 'abc']
        expect(last_response).to have_attributes(status: 400, body: '{"error":"names format is invalid"}')
      end

      it 'refuses nil items' do
        get '/custom_message/regexp_with_array', names: [nil, 'abc']
        expect(last_response).to have_attributes(status: 400, body: '{"error":"names can\'t be nil"}')
      end

      it 'accepts valid items' do
        get '/custom_message/regexp_with_array', names: ['bob']
        expect(last_response.status).to eq(200)
      end

      it 'accepts nil instead of array' do
        get '/custom_message/regexp_with_array', names: nil
        expect(last_response.status).to eq(200)
      end
    end
  end

  describe 'on a Set' do
    let(:app) do
      Class.new(Grape::API) do
        format :json
        params { optional :names, type: Set[String], regexp: /\A[a-z]+\z/ }
        get('/') { params[:names].to_a }
      end
    end

    it 'accepts a Set whose elements all match' do
      get '/', names: %w[bob abc]
      expect(last_response).to have_attributes(status: 200, parse_json_body: %w[bob abc])
    end

    it 'rejects a Set with an element that does not match' do
      get '/', names: ['bob', 'invalid name']
      expect(last_response).to have_attributes(status: 400, parse_json_body: { 'error' => 'names is invalid' })
    end
  end
end
