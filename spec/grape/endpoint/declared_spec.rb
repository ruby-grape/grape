# frozen_string_literal: true

describe Grape::Endpoint do
  subject { Class.new(Grape::API) }

  let(:app) { subject }

  it 'uses the current request helper for a given condition reevaluated by declared' do
    subject.format :json
    subject.helpers do
      def wanted?(value)
        value == headers['X-Wanted']
      end
    end
    subject.params do
      optional :a
      given(a: ->(value) { wanted?(value) }) { optional :b }
    end
    subject.get('/') { declared(params, evaluate_given: true) }

    get '/', { a: 'x', b: 'y' }, 'HTTP_X_WANTED' => 'x'
    expect(last_response).to be_successful
    expect(JSON.parse(last_response.body)).to eq('a' => 'x', 'b' => 'y')

    get '/', { a: 'x', b: 'y' }, 'HTTP_X_WANTED' => 'other'
    expect(last_response).to be_successful
    expect(JSON.parse(last_response.body)).to eq('a' => 'x')
  end

  describe '#declared' do
    before do
      subject.format :json
      subject.params do
        requires :first
        optional :second
        optional :third, default: 'third-default'
        optional :multiple_types, types: [Integer, String]
        optional :nested, type: Hash do
          optional :fourth
          optional :fifth
          optional :nested_two, type: Hash do
            optional :sixth
            optional :nested_three, type: Hash do
              optional :seventh
            end
          end
          optional :nested_arr, type: Array do
            optional :eighth
          end
          optional :empty_arr, type: Array
          optional :empty_typed_arr, type: Array[String]
          optional :empty_hash, type: Hash
          optional :empty_set, type: Set
          optional :empty_typed_set, type: Set[String]
        end
        optional :arr, type: Array do
          optional :nineth
        end
        optional :empty_arr, type: Array
        optional :empty_typed_arr, type: Array[String]
        optional :empty_hash, type: Hash
        optional :empty_hash_two, type: Hash
        optional :empty_set, type: Set
        optional :empty_typed_set, type: Set[String]
        optional :empty_variant_set, type: Set[Integer, String]
      end
    end

    context 'when params are not built with default class' do
      it 'returns an object that corresponds with the params class - hash with indifferent access' do
        subject.params do
          build_with :hash_with_indifferent_access
        end
        subject.get '/declared' do
          d = declared(params, include_missing: true)
          { declared_class: d.class.to_s }
        end

        get '/declared?first=present'
        expect(last_response.parse_json_body['declared_class']).to eq('ActiveSupport::HashWithIndifferentAccess')
      end

      it 'returns an object that corresponds with the params class - hash' do
        subject.params do
          build_with :hash
        end
        subject.get '/declared' do
          d = declared(params, include_missing: true)
          { declared_class: d.class.to_s }
        end

        get '/declared?first=present'
        expect(last_response.parse_json_body['declared_class']).to eq('Hash')
      end
    end

    it 'shows nil for nested params if include_missing is true' do
      subject.get '/declared' do
        declared(params, include_missing: true)
      end

      get '/declared?first=present'
      expect(last_response).to be_successful
      expect(last_response.parse_json_body['nested']['fourth']).to be_nil
    end

    it 'shows nil for multiple allowed types if include_missing is true' do
      subject.get '/declared' do
        declared(params, include_missing: true)
      end

      get '/declared?first=present'
      expect(last_response).to be_successful
      expect(last_response.parse_json_body['multiple_types']).to be_nil
    end

    it 'does not work in a before filter' do
      subject.before do
        declared(params)
      end
      subject.get('/declared') { declared(params) }

      expect { get('/declared') }.to raise_error(
        Grape::DSL::InsideRoute::MethodNotYetAvailable
      )
    end

    # The params are not validated, coerced or given their defaults yet, so
    # it answered nil for a param with a default (#1145).
    it 'is deprecated in a before_validation filter' do
      subject.before_validation do
        declared(params)
      end
      subject.get('/declared') { declared(params) }

      expect { get('/declared') }.to raise_error(
        ActiveSupport::DeprecationException, /Calling `declared` in a `before_validation` filter is deprecated/
      )
    end

    it 'is not deprecated in an after_validation filter, a finally filter or the endpoint, nor on an OPTIONS request' do
      subject.after_validation { declared(params) }
      subject.finally { declared(params) }
      subject.get('/declared') { declared(params) }

      get '/declared?first=present'
      expect(last_response).to be_successful
      options '/declared'
      expect(last_response.status).to eq(204)
    end

    it 'is not deprecated in a finally filter after a before_validation filter halted' do
      subject.before_validation { error!('halted', 400) }
      subject.finally { declared(params) }
      subject.get('/declared') { 'never' }

      get '/declared'
      expect(last_response.status).to eq(400)
    end

    it 'has as many keys as there are declared params' do
      subject.get '/declared' do
        declared(params)
      end
      get '/declared?first=present'
      expect(last_response).to be_successful
      expect(last_response.parse_json_body.keys.size).to eq(13)
    end

    it 'has a optional param with default value all the time' do
      subject.get '/declared' do
        declared(params)
      end
      get '/declared?first=one'
      expect(last_response).to have_attributes(status: 200, parse_json_body: include('third' => 'third-default'))
    end

    it 'builds nested params' do
      subject.get '/declared' do
        declared(params)
      end

      get '/declared?first=present&nested[fourth]=1'
      expect(last_response).to be_successful
      expect(last_response.parse_json_body['nested'].keys.size).to eq 9
    end

    it 'builds arrays correctly' do
      subject.params do
        requires :first
        optional :second, type: Array
      end
      subject.post('/declared') { declared(params) }

      post '/declared', first: 'present', second: ['present']
      expect(last_response).to be_created

      body = last_response.parse_json_body
      expect(body['second']).to eq(['present'])
    end

    it 'builds nested params when given array' do
      subject.get '/dummy'
      subject.params do
        requires :first
        optional :second
        optional :third, default: 'third-default'
        optional :nested, type: Array do
          optional :fourth
        end
      end
      subject.get '/declared' do
        declared(params)
      end

      get '/declared?first=present&nested[][fourth]=1&nested[][fourth]=2'
      expect(last_response).to be_successful
      expect(last_response.parse_json_body['nested'].size).to eq 2
    end

    context 'when the param is missing and include_missing=false' do
      before do
        subject.get('/declared') { declared(params, include_missing: false) }
      end

      it 'sets nested objects to be nil' do
        get '/declared?first=present'
        expect(last_response).to be_successful
        expect(last_response.parse_json_body['nested']).to be_nil
      end
    end

    context 'when the param is missing and include_missing=true' do
      before do
        subject.get('/declared') { declared(params, include_missing: true) }
      end

      it 'sets objects with type=Hash to be a hash' do
        get '/declared?first=present'
        expect(last_response).to be_successful

        body = last_response.parse_json_body
        expect(body['empty_hash']).to eq({})
        expect(body['empty_hash_two']).to eq({})
        expect(body['nested']).to be_a(Hash)
        expect(body['nested']['empty_hash']).to eq({})
        expect(body['nested']['nested_two']).to be_a(Hash)
      end

      it 'sets objects with type=Set to be a set' do
        get '/declared?first=present'
        expect(last_response).to be_successful
        json_empty_set = JSON.parse(Set.new.to_json)

        body = last_response.parse_json_body
        expect(body['empty_set']).to eq(json_empty_set)
        expect(body['empty_typed_set']).to eq(json_empty_set)
        expect(body['nested']['empty_set']).to eq(json_empty_set)
        expect(body['nested']['empty_typed_set']).to eq(json_empty_set)
      end

      it 'sets objects with type=Set[Integer, String] (variant collection) to be a set' do
        get '/declared?first=present'
        expect(last_response).to be_successful

        body = last_response.parse_json_body
        expect(body['empty_variant_set']).to eq(JSON.parse(Set.new.to_json))
      end

      it 'sets objects with type=Array to be an array' do
        get '/declared?first=present'
        expect(last_response).to be_successful

        body = last_response.parse_json_body
        expect(body['empty_arr']).to eq([])
        expect(body['empty_typed_arr']).to eq([])
        expect(body['arr']).to eq([])
        expect(body['nested']['empty_arr']).to eq([])
        expect(body['nested']['empty_typed_arr']).to eq([])
        expect(body['nested']['nested_arr']).to eq([])
      end

      it 'includes all declared children when type=Hash' do
        get '/declared?first=present'
        expect(last_response).to be_successful

        body = last_response.parse_json_body
        expect(body['nested'].keys).to eq(%w[fourth fifth nested_two nested_arr empty_arr empty_typed_arr empty_hash empty_set empty_typed_set])
        expect(body['nested']['nested_two'].keys).to eq(%w[sixth nested_three])
        expect(body['nested']['nested_two']['nested_three'].keys).to eq(%w[seventh])
      end
    end

    it 'filters out any additional params that are given' do
      subject.get '/declared' do
        declared(params)
      end
      get '/declared?first=one&other=two'
      expect(last_response).to be_successful
      expect(last_response.parse_json_body.key?(:other)).to be false
    end

    it 'stringifies if that option is passed' do
      subject.get '/declared' do
        declared(params, stringify: true)
      end

      get '/declared?first=one&other=two'
      expect(last_response).to have_attributes(status: 200, parse_json_body: include('first' => 'one'))
    end

    it 'does not include missing attributes if that option is passed' do
      subject.get '/declared' do
        error! 'expected nil', 400 if declared(params, include_missing: false).key?(:second)
        ''
      end

      get '/declared?first=one&other=two'
      expect(last_response).to be_successful
    end

    it 'does not include renamed missing attributes if that option is passed' do
      subject.params do
        optional :renamed_original, as: :renamed
      end
      subject.get '/declared' do
        error! 'expected nil', 400 if declared(params, include_missing: false).key?(:renamed)
        ''
      end

      get '/declared?first=one&other=two'
      expect(last_response).to be_successful
    end

    it 'includes attributes with value that evaluates to false' do
      subject.params do
        requires :first
        optional :boolean
      end

      subject.post '/declared' do
        error!('expected false', 400) if declared(params, include_missing: false)[:boolean] != false
        ''
      end

      post '/declared', { first: 'one', boolean: false }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response).to be_created
    end

    it 'includes attributes with value that evaluates to nil' do
      subject.params do
        requires :first
        optional :second
      end

      subject.post '/declared' do
        error!('expected nil', 400) unless declared(params, include_missing: false)[:second].nil?
        ''
      end

      post '/declared', { first: 'one', second: nil }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response).to be_created
    end

    it 'includes missing attributes with defaults when there are nested hashes' do
      subject.get '/dummy'

      subject.params do
        requires :first
        optional :second
        optional :third, default: nil
        optional :nested, type: Hash do
          optional :fourth, default: nil
          optional :fifth, default: nil
          requires :nested_nested, type: Hash do
            optional :sixth, default: 'sixth-default'
            optional :seven, default: nil
          end
        end
      end

      subject.get '/declared' do
        declared(params, include_missing: false)
      end

      get '/declared?first=present&nested[fourth]=&nested[nested_nested][sixth]=sixth'
      json = last_response.parse_json_body
      expect(last_response).to be_successful
      expect(json['first']).to eq 'present'
      expect(json['nested'].keys).to eq %w[fourth fifth nested_nested]
      expect(json['nested']['fourth']).to eq ''
      expect(json['nested']['nested_nested'].keys).to eq %w[sixth seven]
      expect(json['nested']['nested_nested']['sixth']).to eq 'sixth'
    end

    it 'does not include missing attributes when there are nested hashes' do
      subject.get '/dummy'

      subject.params do
        requires :first
        optional :second
        optional :third
        optional :nested, type: Hash do
          optional :fourth
          optional :fifth
        end
      end

      subject.get '/declared' do
        declared(params, include_missing: false)
      end

      get '/declared?first=present&nested[fourth]=4'
      json = last_response.parse_json_body
      expect(last_response).to be_successful
      expect(json['first']).to eq 'present'
      expect(json['nested'].keys).to eq %w[fourth]
      expect(json['nested']['fourth']).to eq '4'
    end
  end

  describe '#declared; call from child namespace' do
    before do
      subject.format :json
      subject.namespace :parent do
        params do
          requires :parent_name, type: String
        end

        namespace ':parent_name' do
          params do
            requires :child_name, type: String
            requires :child_age, type: Integer
          end

          namespace ':child_name' do
            params do
              requires :grandchild_name, type: String
            end

            get ':grandchild_name' do
              {
                'params' => params,
                'without_parent_namespaces' => declared(params, include_parent_namespaces: false),
                'with_parent_namespaces' => declared(params, include_parent_namespaces: true)
              }
            end
          end
        end
      end

      get '/parent/foo/bar/baz', child_age: 5, extra: 'hello'
    end

    let(:parsed_response) { last_response.parse_json_body(symbolize_names: true) }

    it { expect(last_response).to be_successful }

    context 'with include_parent_namespaces: false' do
      it 'returns declared parameters only from current namespace' do
        expect(parsed_response[:without_parent_namespaces]).to eq(
          grandchild_name: 'baz'
        )
      end
    end

    context 'with include_parent_namespaces: true' do
      it 'returns declared parameters from every parent namespace' do
        expect(parsed_response[:with_parent_namespaces]).to eq(
          parent_name: 'foo',
          child_name: 'bar',
          grandchild_name: 'baz',
          child_age: 5
        )
      end
    end

    context 'without declaration' do
      it 'returns all requested parameters' do
        expect(parsed_response[:params]).to eq(
          parent_name: 'foo',
          child_name: 'bar',
          grandchild_name: 'baz',
          child_age: 5,
          extra: 'hello'
        )
      end
    end
  end

  describe '#declared; from a nested mounted endpoint' do
    before do
      doubly_mounted = Class.new(Grape::API)
      doubly_mounted.namespace :more do
        params do
          requires :y, type: Integer
        end
        route_param :y do
          get do
            {
              params:,
              declared_params: declared(params)
            }
          end
        end
      end

      mounted = Class.new(Grape::API)
      mounted.namespace :another do
        params do
          requires :mount_space, type: Integer
        end
        route_param :mount_space do
          mount doubly_mounted
        end
      end

      subject.format :json
      subject.namespace :something do
        params do
          requires :id, type: Integer
        end
        resource ':id' do
          mount mounted
        end
      end
    end

    it 'can access parent attributes' do
      get '/something/123/another/456/more/789'
      expect(last_response).to be_successful
      json = last_response.parse_json_body(symbolize_names: true)

      # test all three levels of params
      expect(json[:declared_params][:y]).to eq 789
      expect(json[:declared_params][:mount_space]).to eq 456
      expect(json[:declared_params][:id]).to eq 123
    end
  end

  describe '#declared; mixed nesting' do
    before do
      subject.format :json
      subject.resource :users do
        route_param :id, type: Integer, desc: 'ID desc' do
          # Adding this causes route_setting(:declared_params) to be nil for the
          # get block in namespace 'foo' below
          get

          namespace 'foo' do
            get do
              {
                params:,
                declared_params: declared(params),
                declared_params_no_parent: declared(params, include_parent_namespaces: false)
              }
            end
          end
        end
      end
    end

    it 'can access parent route_param' do
      get '/users/123/foo', bar: 'bar'
      expect(last_response).to be_successful
      json = last_response.parse_json_body(symbolize_names: true)

      expect(json[:declared_params][:id]).to eq 123
      expect(json[:declared_params_no_parent][:id]).to be_nil
    end
  end

  describe '#declared; with multiple route_param' do
    before do
      mounted = Class.new(Grape::API)
      mounted.namespace :albums do
        get do
          declared(params)
        end
      end

      subject.format :json
      subject.namespace :artists do
        route_param :id, type: Integer do
          get do
            declared(params)
          end

          params do
            requires :filter, type: String
          end
          get :some_route do
            declared(params)
          end
        end

        route_param :artist_id, type: Integer do
          namespace :compositions do
            get do
              declared(params)
            end
          end
        end

        route_param :compositor_id, type: Integer do
          mount mounted
        end
      end
    end

    it 'return only :id without :artist_id' do
      get '/artists/1'
      json = last_response.parse_json_body(symbolize_names: true)

      expect(json).to be_key(:id)
      expect(json).not_to be_key(:artist_id)
    end

    it 'return only :artist_id without :id' do
      get '/artists/1/compositions'
      json = last_response.parse_json_body(symbolize_names: true)

      expect(json).to be_key(:artist_id)
      expect(json).not_to be_key(:id)
    end

    it 'return :filter and :id parameters in declared for second enpoint inside route_param' do
      get '/artists/1/some_route', filter: 'some_filter'
      json = last_response.parse_json_body(symbolize_names: true)

      expect(json).to be_key(:filter)
      expect(json).to be_key(:id)
      expect(json).not_to be_key(:artist_id)
    end

    it 'return :compositor_id for mounter in route_param' do
      get '/artists/1/albums'
      json = last_response.parse_json_body(symbolize_names: true)

      expect(json).to be_key(:compositor_id)
      expect(json).not_to be_key(:id)
      expect(json).not_to be_key(:artist_id)
    end
  end

  describe 'parameter renaming' do
    context 'with a deeply nested parameter structure' do
      let(:params) do
        {
          i_a: 'a',
          i_b: {
            i_c: 'c',
            i_d: {
              i_e: {
                i_f: 'f',
                i_g: 'g',
                i_h: [
                  {
                    i_ha: 'ha1',
                    i_hb: {
                      i_hc: 'c'
                    }
                  },
                  {
                    i_ha: 'ha2',
                    i_hb: {
                      i_hc: 'c'
                    }
                  }
                ]
              }
            }
          }
        }
      end
      let(:declared) do
        {
          o_a: 'a',
          o_b: {
            o_c: 'c',
            o_d: {
              o_e: {
                o_f: 'f',
                o_g: 'g',
                o_h: [
                  {
                    o_ha: 'ha1',
                    o_hb: {
                      o_hc: 'c'
                    }
                  },
                  {
                    o_ha: 'ha2',
                    o_hb: {
                      o_hc: 'c'
                    }
                  }
                ]
              }
            }
          }
        }
      end
      let(:params_keys) do
        [
          'i_a',
          'i_b',
          'i_b[i_c]',
          'i_b[i_d]',
          'i_b[i_d][i_e]',
          'i_b[i_d][i_e][i_f]',
          'i_b[i_d][i_e][i_g]',
          'i_b[i_d][i_e][i_h]',
          'i_b[i_d][i_e][i_h][i_ha]',
          'i_b[i_d][i_e][i_h][i_hb]',
          'i_b[i_d][i_e][i_h][i_hb][i_hc]'
        ]
      end

      before do
        subject.format :json
        subject.params do
          optional :i_a, type: String, as: :o_a
          optional :i_b, type: Hash, as: :o_b do
            optional :i_c, type: String, as: :o_c
            optional :i_d, type: Hash, as: :o_d do
              optional :i_e, type: Hash, as: :o_e do
                optional :i_f, type: String, as: :o_f
                optional :i_g, type: String, as: :o_g
                optional :i_h, type: Array, as: :o_h do
                  optional :i_ha, type: String, as: :o_ha
                  optional :i_hb, type: Hash, as: :o_hb do
                    optional :i_hc, type: String, as: :o_hc
                  end
                end
              end
            end
          end
        end
        subject.post '/test' do
          declared(params, include_missing: false)
        end
        subject.post '/test/no-mod' do
          before = params.to_h
          declared(params, include_missing: false)
          after = params.to_h
          { before:, after: }
        end
      end

      it 'generates the correct parameter names for documentation' do
        expect(subject.routes.first.params.keys).to match(params_keys)
      end

      it 'maps the renamed parameter correctly' do
        post '/test', **params
        expect(last_response.parse_json_body(symbolize_names: true)).to \
          match(declared)
      end

      it 'maps no parameters when none are given' do
        post '/test'
        expect(last_response.parse_json_body).to match({})
      end

      it 'does not modify the request params' do
        post '/test/no-mod', **params
        result = last_response.parse_json_body(symbolize_names: true)
        expect(result[:before]).to match(result[:after])
      end
    end

    context 'with a renamed root parameter' do
      before do
        subject.format :json
        subject.params do
          optional :email_address, type: String, regexp: /.+@.+/, as: :email
        end
        subject.post '/test' do
          declared(params, include_missing: false)
        end
      end

      it 'generates the correct parameter names for documentation' do
        expect(subject.routes.first.params.keys).to match(%w[email_address])
      end

      it 'maps the renamed parameter correctly (original name)' do
        post '/test', email_address: 'test@example.com'
        expect(last_response.parse_json_body).to \
          match('email' => 'test@example.com')
      end

      it 'validates the renamed parameter correctly (original name)' do
        post '/test', email_address: 'bad[at]example.com'
        expect(last_response.parse_json_body).to \
          match('error' => 'email_address is invalid')
      end

      it 'ignores the renamed parameter (as name)' do
        post '/test', email: 'test@example.com'
        expect(last_response.parse_json_body).to match({})
      end
    end

    context 'with a renamed hash with nested parameters' do
      before do
        subject.format :json
        subject.params do
          optional :address, type: Hash, as: :address_attributes do
            optional :street, type: String, values: ['Street 1', 'Street 2'],
                              default: 'Street 1'
            optional :city, type: String
          end
        end
        subject.post '/test' do
          declared(params, include_missing: false)
        end
      end

      it 'generates the correct parameter names for documentation' do
        expect(subject.routes.first.params.keys).to \
          match(%w[address address[street] address[city]])
      end

      it 'maps the renamed parameter correctly (original name)' do
        post '/test', address: { city: 'Berlin', street: 'Street 2', t: 't' }
        expect(last_response.parse_json_body).to \
          match('address_attributes' => { 'city' => 'Berlin',
                                          'street' => 'Street 2' })
      end

      it 'validates the renamed parameter correctly (original name)' do
        post '/test', address: { street: 'unknown' }
        expect(last_response.parse_json_body).to \
          match('error' => 'address[street] does not have a valid value')
      end

      it 'ignores the renamed parameter (as name)' do
        post '/test', address_attributes: { city: 'Berlin', unknown: '1' }
        expect(last_response.parse_json_body).to match({})
      end
    end

    context 'with a renamed hash with nested renamed parameter' do
      before do
        subject.format :json
        subject.params do
          optional :user, type: Hash, as: :user_attributes do
            optional :email_address, type: String, regexp: /.+@.+/, as: :email
          end
        end
        subject.post '/test' do
          declared(params, include_missing: false)
        end
      end

      it 'generates the correct parameter names for documentation' do
        expect(subject.routes.first.params.keys).to \
          match(%w[user user[email_address]])
      end

      it 'maps the renamed parameter correctly (original name)' do
        post '/test', user: { email_address: 'test@example.com' }
        expect(last_response.parse_json_body).to \
          match('user_attributes' => { 'email' => 'test@example.com' })
      end

      it 'validates the renamed parameter correctly (original name)' do
        post '/test', user: { email_address: 'bad[at]example.com' }
        expect(last_response.parse_json_body).to \
          match('error' => 'user[email_address] is invalid')
      end

      it 'ignores the renamed parameter (as name, 1)' do
        post '/test', user: { email: 'test@example.com' }
        expect(last_response.parse_json_body).to \
          match({ 'user_attributes' => {} })
      end

      it 'ignores the renamed parameter (as name, 2)' do
        post '/test', user_attributes: { email_address: 'test@example.com' }
        expect(last_response.parse_json_body).to match({})
      end

      it 'ignores the renamed parameter (as name, 3)' do
        post '/test', user_attributes: { email: 'test@example.com' }
        expect(last_response.parse_json_body).to match({})
      end
    end

    context 'with a renamed field inside `given` block nested in hashes' do
      before do
        subject.format :json
        subject.params do
          requires :a, type: Hash do
            optional :c, type: String
            given :c do
              requires :b, type: Hash do
                requires :input_field, as: :output_field
              end
            end
          end
        end
        subject.post '/test' do
          declared(params)
        end
      end

      it 'renames parameter input_field to output_field' do
        post '/test', { a: { b: { input_field: 'value' }, c: 'value2' } }

        expect(last_response.parse_json_body).to \
          match('a' => { 'b' => { 'output_field' => 'value' }, 'c' => 'value2' })
      end
    end
  end

  describe 'optional_array' do
    subject { last_response }

    let(:app) do
      Class.new(Grape::API) do
        params do
          requires :z, type: Array do
            optional :a, type: Integer
          end
        end

        post do
          declared(params, include_missing: false)
        end
      end
    end

    before { post '/', { z: [] } }

    it { is_expected.to be_successful }
  end

  describe 'Array elements that are not a Hash' do
    let(:app) do
      Class.new(Grape::API) do
        format :json

        params do
          optional :items, type: Array do
            requires :id, type: Integer
            optional :name, type: String
          end
        end
        post('/items') { declared(params) }

        params do
          requires :tags, type: Array do
            optional :label, type: String
          end
        end
        post('/tags') { declared(params, include_missing: false) }
      end
    end

    it 'returns the elements of an optional Array that are all blank as they came in' do
      post_with_json '/items', items: [nil, '']
      expect(last_response).to have_attributes(status: 201, parse_json_body: { 'items' => [nil, ''] })
    end

    it 'returns the elements of an Array of optional params that are all blank as they came in' do
      post_with_json '/tags', tags: [' ', false]
      expect(last_response).to have_attributes(status: 201, parse_json_body: { 'tags' => [' ', false] })
    end

    it 'never sees a blank element sent with others' do
      post_with_json '/items', items: [nil, { id: 1, junk: 2 }, '']
      expect(last_response.status).to eq(400)
    end
  end

  describe 'a value that is not a Hash where nested params are declared' do
    let(:app) do
      Class.new(Grape::API) do
        format :json

        params do
          optional :shipping, type: Grape::API::Boolean
          given :shipping do
            optional :address, type: Hash do
              optional :city, type: String
            end
          end
        end
        post('/') { declared(params) }
      end
    end

    # The given's dependency is not met, so nothing validates address.
    it 'returns it as it came in' do
      post_with_json '/', address: 'somewhere'
      expect(last_response).to have_attributes(status: 201, parse_json_body: { 'shipping' => nil, 'address' => 'somewhere' })
    end
  end

  describe 'a param a desc documents in its own way' do
    let(:app) do
      Class.new(Grape::API) do
        format :json

        desc 'documented by hand', params: { 'limit' => { type: Integer }, 'note' => 'free text', 'ids' => { type: 'Array' } }
        params do
          optional :limit, type: Integer
          optional :note, type: String
          optional :ids, type: String
        end
        get('/') { declared(params) }
      end
    end

    # The type decides the empty value a param that was not passed stands
    # for, and only a type spelled as a String names one.
    it 'has the empty value of the type the desc names, and none when it names no type as a String' do
      get '/'
      expect(last_response).to have_attributes(status: 200, parse_json_body: { 'limit' => nil, 'note' => nil, 'ids' => [] })
    end
  end

  describe 'a param named by the configuration' do
    let(:api) do
      Class.new(Grape::API) do
        format :json

        params do
          requires configuration[:name], type: String
          optional :tags, type: Array
        end
        get('/') { declared(params) }
      end
    end
    let(:app) do
      mounted = api
      Class.new(Grape::API) { mount mounted, with: { name: :title } }
    end

    it 'compiles before the API is mounted, when it has no name yet' do
      expect { api.compile! }.not_to raise_error
    end

    it 'is filed under the name the API is mounted with' do
      get '/', title: 'grape', junk: 1
      expect(last_response).to have_attributes(status: 200, parse_json_body: { 'title' => 'grape', 'tags' => [] })
    end
  end

  describe 'an empty value' do
    let(:app) do
      Class.new(Grape::API) do
        format :json

        params do
          optional :tags, type: Array
          optional :meta, type: Hash
          optional :ids, type: Set
        end
        get '/' do
          first = declared(params)
          first[:tags] << 'filled'
          first[:meta][:filled] = true
          first[:ids] << 1
          declared(params).transform_values(&:size)
        end
      end
    end

    it 'is a new one for every call' do
      2.times do
        get '/'
        expect(last_response.parse_json_body).to eq('tags' => 0, 'meta' => 0, 'ids' => 0)
      end
    end
  end
end
