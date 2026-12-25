# frozen_string_literal: true

describe Grape::Validations::Validators::AllowBlankValidator do
  describe 'bad encoding' do
    let(:app) do
      Class.new(Grape::API) do
        default_format :json

        params do
          requires :name, type: String, allow_blank: false
        end
        get '/bad_encoding'
      end
    end

    context 'when value has bad encoding' do
      it 'does not raise an error' do
        expect { get('/bad_encoding', { name: "Hello \x80" }) }.not_to raise_error
      end
    end
  end

  describe '/disallow_blank' do
    let(:app) do
      Class.new(Grape::API) do
        default_format :json

        params do
          requires :name, allow_blank: false
        end
        get '/disallow_blank'
      end
    end

    it 'refuses empty string' do
      get '/disallow_blank', name: ''
      expect(last_response.status).to eq(400)
    end

    it 'refuses only whitespaces' do
      get '/disallow_blank', name: '   '
      expect(last_response.status).to eq(400)

      get '/disallow_blank', name: "  \n "
      expect(last_response.status).to eq(400)

      get '/disallow_blank', name: "\n"
      expect(last_response.status).to eq(400)
    end

    it 'refuses nil' do
      get '/disallow_blank', name: nil
      expect(last_response.status).to eq(400)
    end

    it 'refuses missing' do
      get '/disallow_blank'
      expect(last_response.status).to eq(400)
    end

    it 'accepts valid input' do
      get '/disallow_blank', name: 'bob'
      expect(last_response.status).to eq(200)
    end
  end

  describe '/opt_disallow_string_blank' do
    let(:app) do
      Class.new(Grape::API) do
        default_format :json

        params do
          optional :name, type: String, allow_blank: false
        end
        get '/opt_disallow_string_blank'
      end
    end

    it 'allows missing optional strings' do
      get 'opt_disallow_string_blank'
      expect(last_response.status).to eq(200)
    end
  end

  describe '/allow_blank' do
    let(:app) do
      Class.new(Grape::API) do
        default_format :json

        params do
          requires :name, allow_blank: true
        end
        get '/allow_blank'
      end
    end

    it 'accepts empty input when allow_blank is true' do
      get '/allow_blank', name: ''
      expect(last_response.status).to eq(200)
    end
  end

  describe 'type-specific blanks' do
    let(:app) do
      Class.new(Grape::API) do
        default_format :json

        params do
          requires :val, type: DateTime, allow_blank: true
        end
        get '/allow_datetime_blank'

        params do
          requires :val, type: DateTime, allow_blank: false
        end
        get '/disallow_datetime_blank'

        params do
          requires :val, type: DateTime
        end
        get '/default_allow_datetime_blank'

        params do
          requires :val, type: Date, allow_blank: true
        end
        get '/allow_date_blank'

        params do
          requires :val, type: Integer, allow_blank: true
        end
        get '/allow_integer_blank'

        params do
          requires :val, type: Float, allow_blank: true
        end
        get '/allow_float_blank'

        params do
          requires :val, type: Symbol, allow_blank: true
        end
        get '/allow_symbol_blank'

        params do
          requires :val, type: Grape::API::Boolean, allow_blank: true
        end
        get '/allow_boolean_blank'

        params do
          requires :val, type: Grape::API::Boolean, allow_blank: false
        end
        get '/disallow_boolean_blank'
      end
    end

    it 'refuses empty string for disallow_datetime_blank' do
      get '/disallow_datetime_blank', val: ''
      expect(last_response.status).to eq(400)
    end

    it 'accepts value when time allow_blank' do
      get '/disallow_datetime_blank', val: Time.now
      expect(last_response.status).to eq(200)
    end

    it 'accepts empty when datetime allow_blank' do
      get '/allow_datetime_blank', val: ''
      expect(last_response.status).to eq(200)
    end

    it 'accepts empty input' do
      get '/default_allow_datetime_blank', val: ''
      expect(last_response.status).to eq(200)
    end

    it 'accepts empty when date allow_blank' do
      get '/allow_date_blank', val: ''
      expect(last_response.status).to eq(200)
    end

    context 'allow_blank when Numeric' do
      it 'accepts empty when integer allow_blank' do
        get '/allow_integer_blank', val: ''
        expect(last_response.status).to eq(200)
      end

      it 'accepts empty when float allow_blank' do
        get '/allow_float_blank', val: ''
        expect(last_response.status).to eq(200)
      end
    end

    it 'accepts empty when symbol allow_blank' do
      get '/allow_symbol_blank', val: ''
      expect(last_response.status).to eq(200)
    end

    it 'accepts empty when boolean allow_blank' do
      get '/allow_boolean_blank', val: ''
      expect(last_response.status).to eq(200)
    end

    it 'accepts false when boolean allow_blank' do
      get '/disallow_boolean_blank', val: false
      expect(last_response.status).to eq(200)
    end
  end

  describe 'in an optional group' do
    let(:app) do
      Class.new(Grape::API) do
        default_format :json

        params do
          optional :user, type: Hash do
            requires :name, allow_blank: false
          end
        end
        get '/disallow_blank_required_param_in_an_optional_group'

        params do
          optional :user, type: Hash do
            requires :name, type: Date, allow_blank: true
          end
        end
        get '/allow_blank_date_param_in_an_optional_group'

        params do
          optional :user, type: Hash do
            optional :name, allow_blank: false
            requires :age
          end
        end
        get '/disallow_blank_optional_param_in_an_optional_group'
      end
    end

    context 'as a required param' do
      it 'accepts a missing group, even with a disallwed blank param' do
        get '/disallow_blank_required_param_in_an_optional_group'
        expect(last_response.status).to eq(200)
      end

      it 'accepts a nested missing date value' do
        get '/allow_blank_date_param_in_an_optional_group', user: { name: '' }
        expect(last_response.status).to eq(200)
      end

      it 'refuses a blank value in an existing group' do
        get '/disallow_blank_required_param_in_an_optional_group', user: { name: '' }
        expect(last_response.status).to eq(400)
      end
    end

    context 'as an optional param' do
      it 'accepts a missing group, even with a disallwed blank param' do
        get '/disallow_blank_optional_param_in_an_optional_group'
        expect(last_response.status).to eq(200)
      end

      it 'accepts a nested missing optional value' do
        get '/disallow_blank_optional_param_in_an_optional_group', user: { age: '29' }
        expect(last_response.status).to eq(200)
      end

      it 'refuses a blank existing value in an existing scope' do
        get '/disallow_blank_optional_param_in_an_optional_group', user: { age: '29', name: '' }
        expect(last_response.status).to eq(400)
      end
    end
  end

  describe 'in a required group' do
    let(:app) do
      Class.new(Grape::API) do
        default_format :json

        params do
          requires :user, type: Hash do
            requires :name, allow_blank: false
          end
        end
        get '/disallow_blank_required_param_in_a_required_group'

        params do
          requires :user, type: Hash do
            requires :name, allow_blank: false
          end
        end
        get '/disallow_string_value_in_a_required_hash_group'

        params do
          requires :user, type: Hash do
            optional :name, allow_blank: false
          end
        end
        get '/disallow_blank_optional_param_in_a_required_group'

        params do
          optional :user, type: Hash do
            optional :name, allow_blank: false
          end
        end
        get '/disallow_string_value_in_an_optional_hash_group'
      end
    end

    context 'as a required param' do
      it 'refuses a blank value in a required existing group' do
        get '/disallow_blank_required_param_in_a_required_group', user: { name: '' }
        expect(last_response.status).to eq(400)
      end

      it 'refuses a string value in a required hash group' do
        get '/disallow_string_value_in_a_required_hash_group', user: ''
        expect(last_response.status).to eq(400)
      end
    end

    context 'as an optional param' do
      it 'accepts a nested missing value' do
        get '/disallow_blank_optional_param_in_a_required_group', user: { age: '29' }
        expect(last_response.status).to eq(200)
      end

      it 'refuses a blank existing value in an existing scope' do
        get '/disallow_blank_optional_param_in_a_required_group', user: { age: '29', name: '' }
        expect(last_response.status).to eq(400)
      end

      it 'refuses a string value in an optional hash group' do
        get '/disallow_string_value_in_an_optional_hash_group', user: ''
        expect(last_response.status).to eq(400)
      end
    end
  end

  describe 'custom message' do
    context 'GET /custom_message' do
      let(:app) do
        Class.new(Grape::API) do
          default_format :json

          params do
            requires :name, allow_blank: { value: false, message: 'has no value' }
          end
          get '/custom_message'
        end
      end

      it 'refuses empty string' do
        get '/custom_message', name: ''
        expect(last_response.body).to eq('{"error":"name has no value"}')
      end

      it 'refuses only whitespaces' do
        get '/custom_message', name: '   '
        expect(last_response.body).to eq('{"error":"name has no value"}')

        get '/custom_message', name: "  \n "
        expect(last_response.body).to eq('{"error":"name has no value"}')

        get '/custom_message', name: "\n"
        expect(last_response.body).to eq('{"error":"name has no value"}')
      end

      it 'refuses nil' do
        get '/custom_message', name: nil
        expect(last_response.body).to eq('{"error":"name has no value"}')
      end

      it 'accepts valid input' do
        get '/custom_message', name: 'bob'
        expect(last_response.status).to eq(200)
      end
    end

    context 'GET /custom_message/disallow_blank_optional_param' do
      let(:app) do
        Class.new(Grape::API) do
          default_format :json

          params do
            optional :name, allow_blank: { value: false, message: 'has no value' }
          end
          get '/custom_message/disallow_blank_optional_param'
        end
      end

      it 'refuses empty string for an optional param' do
        get '/custom_message/disallow_blank_optional_param', name: ''
        expect(last_response.body).to eq('{"error":"name has no value"}')
      end
    end

    context 'GET /custom_message/allow_blank' do
      let(:app) do
        Class.new(Grape::API) do
          default_format :json

          params do
            requires :name, allow_blank: true
          end
          get '/custom_message/allow_blank'
        end
      end

      it 'accepts empty input when allow_blank is true' do
        get '/custom_message/allow_blank', name: ''
        expect(last_response.status).to eq(200)
      end
    end

    context 'GET /custom_message/allow_datetime_blank' do
      let(:app) do
        Class.new(Grape::API) do
          default_format :json

          params do
            requires :val, type: DateTime, allow_blank: true
          end
          get '/custom_message/allow_datetime_blank'
        end
      end

      it 'accepts empty when datetime allow_blank' do
        get '/custom_message/allow_datetime_blank', val: ''
        expect(last_response.status).to eq(200)
      end
    end

    context 'GET /custom_message/default_allow_datetime_blank' do
      let(:app) do
        Class.new(Grape::API) do
          default_format :json

          params do
            requires :val, type: DateTime
          end
          get '/custom_message/default_allow_datetime_blank'
        end
      end

      it 'accepts empty input' do
        get '/custom_message/default_allow_datetime_blank', val: ''
        expect(last_response.status).to eq(200)
      end
    end

    context 'GET /custom_message/allow_date_blank' do
      let(:app) do
        Class.new(Grape::API) do
          default_format :json

          params do
            requires :val, type: Date, allow_blank: true
          end
          get '/custom_message/allow_date_blank'
        end
      end

      it 'accepts empty when date allow_blank' do
        get '/custom_message/allow_date_blank', val: ''
        expect(last_response.status).to eq(200)
      end
    end

    context 'allow_blank when Numeric' do
      context 'GET /custom_message/allow_integer_blank' do
        let(:app) do
          Class.new(Grape::API) do
            default_format :json

            params do
              requires :val, type: Integer, allow_blank: true
            end
            get '/custom_message/allow_integer_blank'
          end
        end

        it 'accepts empty when integer allow_blank' do
          get '/custom_message/allow_integer_blank', val: ''
          expect(last_response.status).to eq(200)
        end
      end

      context 'GET /custom_message/allow_float_blank' do
        let(:app) do
          Class.new(Grape::API) do
            default_format :json

            params do
              requires :val, type: Float, allow_blank: true
            end
            get '/custom_message/allow_float_blank'
          end
        end

        it 'accepts empty when float allow_blank' do
          get '/custom_message/allow_float_blank', val: ''
          expect(last_response.status).to eq(200)
        end
      end
    end

    context 'GET /custom_message/allow_symbol_blank' do
      let(:app) do
        Class.new(Grape::API) do
          default_format :json

          params do
            requires :val, type: Symbol, allow_blank: true
          end
          get '/custom_message/allow_symbol_blank'
        end
      end

      it 'accepts empty when symbol allow_blank' do
        get '/custom_message/allow_symbol_blank', val: ''
        expect(last_response.status).to eq(200)
      end
    end

    context 'GET /custom_message/allow_boolean_blank' do
      let(:app) do
        Class.new(Grape::API) do
          default_format :json

          params do
            requires :val, type: Grape::API::Boolean, allow_blank: true
          end
          get '/custom_message/allow_boolean_blank'
        end
      end

      it 'accepts empty when boolean allow_blank' do
        get '/custom_message/allow_boolean_blank', val: ''
        expect(last_response.status).to eq(200)
      end
    end

    context 'GET /custom_message/disallow_boolean_blank' do
      let(:app) do
        Class.new(Grape::API) do
          default_format :json

          params do
            requires :val, type: Grape::API::Boolean, allow_blank: { value: false, message: 'has no value' }
          end
          get '/custom_message/disallow_boolean_blank'
        end
      end

      it 'accepts false when boolean disallow_blank' do
        get '/custom_message/disallow_boolean_blank', val: false
        expect(last_response.status).to eq(200)
      end
    end

    context 'in an optional group' do
      context 'GET /custom_message/disallow_blank_required_param_in_an_optional_group' do
        let(:app) do
          Class.new(Grape::API) do
            default_format :json

            params do
              optional :user, type: Hash do
                requires :name, allow_blank: { value: false, message: 'has no value' }
              end
            end
            get '/custom_message/disallow_blank_required_param_in_an_optional_group'
          end
        end

        it 'accepts a missing group, even with a disallwed blank param' do
          get '/custom_message/disallow_blank_required_param_in_an_optional_group'
          expect(last_response.status).to eq(200)
        end

        it 'refuses a blank value in an existing group' do
          get '/custom_message/disallow_blank_required_param_in_an_optional_group', user: { name: '' }
          expect(last_response).to have_attributes(status: 400, body: '{"error":"user[name] has no value"}')
        end
      end

      context 'GET /custom_message/allow_blank_date_param_in_an_optional_group' do
        let(:app) do
          Class.new(Grape::API) do
            default_format :json

            params do
              optional :user, type: Hash do
                requires :name, type: Date, allow_blank: true
              end
            end
            get '/custom_message/allow_blank_date_param_in_an_optional_group'
          end
        end

        it 'accepts a nested missing date value' do
          get '/custom_message/allow_blank_date_param_in_an_optional_group', user: { name: '' }
          expect(last_response.status).to eq(200)
        end
      end

      context 'GET /custom_message/disallow_blank_optional_param_in_an_optional_group' do
        let(:app) do
          Class.new(Grape::API) do
            default_format :json

            params do
              optional :user, type: Hash do
                optional :name, allow_blank: { value: false, message: 'has no value' }
                requires :age
              end
            end
            get '/custom_message/disallow_blank_optional_param_in_an_optional_group'
          end
        end

        it 'accepts a missing group, even with a disallwed blank param' do
          get '/custom_message/disallow_blank_optional_param_in_an_optional_group'
          expect(last_response.status).to eq(200)
        end

        it 'accepts a nested missing optional value' do
          get '/custom_message/disallow_blank_optional_param_in_an_optional_group', user: { age: '29' }
          expect(last_response.status).to eq(200)
        end

        it 'refuses a blank existing value in an existing scope' do
          get '/custom_message/disallow_blank_optional_param_in_an_optional_group', user: { age: '29', name: '' }
          expect(last_response).to have_attributes(status: 400, body: '{"error":"user[name] has no value"}')
        end
      end
    end

    context 'in a required group' do
      context 'GET /custom_message/disallow_blank_required_param_in_a_required_group' do
        let(:app) do
          Class.new(Grape::API) do
            default_format :json

            params do
              requires :user, type: Hash do
                requires :name, allow_blank: { value: false, message: 'has no value' }
              end
            end
            get '/custom_message/disallow_blank_required_param_in_a_required_group'
          end
        end

        it 'refuses a blank value in a required existing group' do
          get '/custom_message/disallow_blank_required_param_in_a_required_group', user: { name: '' }
          expect(last_response).to have_attributes(status: 400, body: '{"error":"user[name] has no value"}')
        end
      end

      context 'GET /custom_message/disallow_string_value_in_a_required_hash_group' do
        let(:app) do
          Class.new(Grape::API) do
            default_format :json

            params do
              requires :user, type: Hash do
                requires :name, allow_blank: { value: false, message: 'has no value' }
              end
            end
            get '/custom_message/disallow_string_value_in_a_required_hash_group'
          end
        end

        it 'refuses a string value in a required hash group' do
          get '/custom_message/disallow_string_value_in_a_required_hash_group', user: ''
          expect(last_response).to have_attributes(status: 400, body: '{"error":"user is invalid, user[name] is missing"}')
        end
      end

      context 'GET /custom_message/disallow_blank_optional_param_in_a_required_group' do
        let(:app) do
          Class.new(Grape::API) do
            default_format :json

            params do
              requires :user, type: Hash do
                optional :name, allow_blank: { value: false, message: 'has no value' }
              end
            end
            get '/custom_message/disallow_blank_optional_param_in_a_required_group'
          end
        end

        it 'accepts a nested missing value' do
          get '/custom_message/disallow_blank_optional_param_in_a_required_group', user: { age: '29' }
          expect(last_response.status).to eq(200)
        end

        it 'refuses a blank existing value in an existing scope' do
          get '/custom_message/disallow_blank_optional_param_in_a_required_group', user: { age: '29', name: '' }
          expect(last_response).to have_attributes(status: 400, body: '{"error":"user[name] has no value"}')
        end
      end

      context 'GET /custom_message/disallow_string_value_in_an_optional_hash_group' do
        let(:app) do
          Class.new(Grape::API) do
            default_format :json

            params do
              optional :user, type: Hash do
                optional :name, allow_blank: { value: false, message: 'has no value' }
              end
            end
            get '/custom_message/disallow_string_value_in_an_optional_hash_group'
          end
        end

        it 'refuses a string value in an optional hash group' do
          get '/custom_message/disallow_string_value_in_an_optional_hash_group', user: ''
          expect(last_response).to have_attributes(status: 400, body: '{"error":"user is invalid"}')
        end
      end
    end
  end

  describe 'in a collection' do
    let(:app) do
      Class.new(Grape::API) do
        format :json

        params do
          optional :strings, type: Array[String], allow_blank: false
          optional :set, type: Set[String], allow_blank: false
          optional :sets, type: Array[Set[String]], allow_blank: false
          optional :numbers, type: Array[Integer], allow_blank: false
          optional :objects, type: Array[JSON], allow_blank: false
          optional :custom, type: Array[String], allow_blank: { value: false, message: 'has a blank' }
          optional :paths, type: Array[Grape::API::RelativePath], allow_blank: false
          optional :nested, type: Array[Array[String]], allow_blank: false
          optional :flags, type: Array[Grape::API::Boolean], allow_blank: false
          optional :bare, type: Array, allow_blank: false
          optional :untyped, allow_blank: false
          optional :allowed, type: Array[String], allow_blank: true
          optional :items, type: Array, allow_blank: false do
            optional :name, type: String
          end
        end
        post('/') { params.to_h.transform_values(&:to_a) }
      end
    end

    def post_json(body)
      post '/', body.to_json, 'CONTENT_TYPE' => 'application/json'
    end

    {
      strings: [[''], [' ', 'a']],
      set: [[''], ['a', nil]],
      sets: [[%w[a], []]],
      numbers: [[1, '']],
      paths: [['a', '']],
      nested: [[['a', '']], [['a'], []]],
      bare: [[''], [nil], [['']]],
      untyped: [['']]
    }.each do |name, values|
      values.each do |value|
        it "refuses #{value} for #{name}" do
          post_json(name => value)
          expect(last_response).to have_attributes(status: 400, parse_json_body: { 'error' => "#{name} is empty" })
        end
      end
    end

    {
      strings: %w[a b],
      set: %w[a b],
      numbers: [0, 1],
      # A Hash in a collection is passed over: its members are params of their own.
      objects: [{ 'a' => '' }, {}],
      custom: %w[a],
      paths: %w[a b/c],
      nested: [%w[a], %w[b c]],
      flags: [false, true],
      bare: ['a', 0, false],
      untyped: %w[a],
      allowed: ['', 'a'],
      items: [{ 'name' => 'a' }, {}]
    }.each do |name, value|
      it "accepts #{value} for #{name}" do
        post_json(name => value)
        expect(last_response).to have_attributes(status: 201, parse_json_body: { name.to_s => value })
      end
    end

    it 'answers with a custom message' do
      post_json(custom: ['a', ''])
      expect(last_response).to have_attributes(status: 400, parse_json_body: { 'error' => 'custom has a blank' })
    end

    ['strings[]=', 'strings[]=a&strings[]=', 'paths[]=', 'numbers[]=1&numbers[]='].each do |query|
      it "refuses #{query} in a query string" do
        post "/?#{query}"
        expect(last_response).to have_attributes(status: 400, parse_json_body: { 'error' => "#{query[/\w+/]} is empty" })
      end
    end
  end
end
