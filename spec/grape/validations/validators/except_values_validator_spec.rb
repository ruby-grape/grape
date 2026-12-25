# frozen_string_literal: true

describe Grape::Validations::Validators::ExceptValuesValidator do
  describe 'IncompatibleOptionValues' do
    subject { api }

    context 'when a default value is set' do
      let(:api) do
        ev = except_values
        dv = default_value
        Class.new(Grape::API) do
          params do
            optional :type, except_values: ev, default: dv
          end
        end
      end

      context 'when default value is in exclude' do
        let(:except_values) { 1..10 }
        let(:default_value) { except_values.to_a.sample }

        it 'raises IncompatibleOptionValues' do
          expect { subject }.to raise_error Grape::Exceptions::IncompatibleOptionValues
        end
      end

      context 'when default array has excluded values' do
        let(:except_values) { 1..10 }
        let(:default_value) { [8, 9, 10] }

        it 'raises IncompatibleOptionValues' do
          expect { subject }.to raise_error Grape::Exceptions::IncompatibleOptionValues
        end
      end
    end

    context 'when type is incompatible' do
      let(:api) do
        Class.new(Grape::API) do
          params do
            optional :type, except_values: 1..10, type: Symbol
          end
        end
      end

      it 'raises IncompatibleOptionValues' do
        expect { subject }.to raise_error Grape::Exceptions::IncompatibleOptionValues
      end
    end
  end

  {
    req_except: {
      requires: { except_values: %w[invalid-type1 invalid-type2 invalid-type3] },
      tests: [
        { value: 'invalid-type1', rc: 400, body: { error: 'type has a value not allowed' }.to_json },
        { value: 'invalid-type3', rc: 400, body: { error: 'type has a value not allowed' }.to_json },
        { value: 'valid-type', rc: 200, body: { type: 'valid-type' }.to_json }
      ]
    },
    req_except_hash: {
      requires: { except_values: { value: %w[invalid-type1 invalid-type2 invalid-type3] } },
      tests: [
        { value: 'invalid-type1', rc: 400, body: { error: 'type has a value not allowed' }.to_json },
        { value: 'invalid-type3', rc: 400, body: { error: 'type has a value not allowed' }.to_json },
        { value: 'valid-type', rc: 200, body: { type: 'valid-type' }.to_json }
      ]
    },
    req_except_custom_message: {
      requires: { except_values: { value: %w[invalid-type1 invalid-type2 invalid-type3], message: 'is not allowed' } },
      tests: [
        { value: 'invalid-type1', rc: 400, body: { error: 'type is not allowed' }.to_json },
        { value: 'invalid-type3', rc: 400, body: { error: 'type is not allowed' }.to_json },
        { value: 'valid-type', rc: 200, body: { type: 'valid-type' }.to_json }
      ]
    },
    req_except_no_value: {
      requires: { except_values: { message: 'is not allowed' } },
      tests: [
        { value: 'invalid-type1', rc: 200, body: { type: 'invalid-type1' }.to_json }
      ]
    },
    req_except_empty: {
      requires: { except_values: [] },
      tests: [
        { value: 'invalid-type1', rc: 200, body: { type: 'invalid-type1' }.to_json }
      ]
    },
    req_except_lambda: {
      requires: { except_values: -> { %w[invalid-type1 invalid-type2 invalid-type3 invalid-type4] } },
      tests: [
        { value: 'invalid-type1', rc: 400, body: { error: 'type has a value not allowed' }.to_json },
        { value: 'invalid-type4', rc: 400, body: { error: 'type has a value not allowed' }.to_json },
        { value: 'valid-type', rc: 200, body: { type: 'valid-type' }.to_json }
      ]
    },
    req_except_lambda_custom_message: {
      requires: { except_values: { value: -> { %w[invalid-type1 invalid-type2 invalid-type3 invalid-type4] }, message: 'is not allowed' } },
      tests: [
        { value: 'invalid-type1', rc: 400, body: { error: 'type is not allowed' }.to_json },
        { value: 'invalid-type4', rc: 400, body: { error: 'type is not allowed' }.to_json },
        { value: 'valid-type', rc: 200, body: { type: 'valid-type' }.to_json }
      ]
    },
    opt_except_default: {
      optional: { except_values: %w[invalid-type1 invalid-type2 invalid-type3], default: 'valid-type2' },
      tests: [
        { value: 'invalid-type1', rc: 400, body: { error: 'type has a value not allowed' }.to_json },
        { value: 'invalid-type3', rc: 400, body: { error: 'type has a value not allowed' }.to_json },
        { value: 'valid-type', rc: 200, body: { type: 'valid-type' }.to_json },
        { rc: 200, body: { type: 'valid-type2' }.to_json }
      ]
    },
    opt_except_lambda_default: {
      optional: { except_values: -> { %w[invalid-type1 invalid-type2 invalid-type3] }, default: 'valid-type2' },
      tests: [
        { value: 'invalid-type1', rc: 400, body: { error: 'type has a value not allowed' }.to_json },
        { value: 'invalid-type3', rc: 400, body: { error: 'type has a value not allowed' }.to_json },
        { value: 'valid-type', rc: 200, body: { type: 'valid-type' }.to_json },
        { rc: 200, body: { type: 'valid-type2' }.to_json }
      ]
    },
    req_except_type_coerce: {
      requires: { type: Integer, except_values: [10, 11] },
      tests: [
        { value: 'invalid-type1', rc: 400, body: { error: 'type is invalid' }.to_json },
        { value: 11, rc: 400, body: { error: 'type has a value not allowed' }.to_json },
        { value: '11', rc: 400, body: { error: 'type has a value not allowed' }.to_json },
        { value: '3', rc: 200, body: { type: 3 }.to_json },
        { value: 3, rc: 200, body: { type: 3 }.to_json }
      ]
    },
    opt_except_type_coerce_default: {
      optional: { type: Integer, except_values: [10, 11], default: 12 },
      tests: [
        { value: 'invalid-type1', rc: 400, body: { error: 'type is invalid' }.to_json },
        { value: 10, rc: 400, body: { error: 'type has a value not allowed' }.to_json },
        { value: '3', rc: 200, body: { type: 3 }.to_json },
        { value: 3, rc: 200, body: { type: 3 }.to_json },
        { rc: 200, body: { type: 12 }.to_json }
      ]
    },
    opt_except_array_type_coerce_default: {
      optional: { type: Array[Integer], except_values: [10, 11], default: 12 },
      tests: [
        { value: 'invalid-type1', rc: 400, body: { error: 'type is invalid' }.to_json },
        { value: 10, rc: 400, body: { error: 'type is invalid' }.to_json },
        { value: [10], rc: 400, body: { error: 'type has a value not allowed' }.to_json },
        { value: ['3'], rc: 200, body: { type: [3] }.to_json },
        { value: [3], rc: 200, body: { type: [3] }.to_json },
        { rc: 200, body: { type: 12 }.to_json }
      ]
    },
    req_except_range: {
      optional: { type: Integer, except_values: 10..12 },
      tests: [
        { value: 11, rc: 400, body: { error: 'type has a value not allowed' }.to_json },
        { value: 13, rc: 200, body: { type: 13 }.to_json }
      ]
    },
    req_except_endless_range: {
      optional: { type: Integer, except_values: 100.. },
      tests: [
        { value: 150, rc: 400, body: { error: 'type has a value not allowed' }.to_json },
        { value: 50, rc: 200, body: { type: 50 }.to_json }
      ]
    },
    req_except_beginless_range: {
      optional: { type: Integer, except_values: ..0 },
      tests: [
        { value: -5, rc: 400, body: { error: 'type has a value not allowed' }.to_json },
        { value: 5, rc: 200, body: { type: 5 }.to_json }
      ]
    }
  }.each do |path, param_def|
    param_def[:tests].each do |t|
      describe "when #{path}" do
        let(:app) do
          Class.new(Grape::API) do
            default_format :json
            params do
              requires :type, **param_def[:requires] if param_def.key? :requires
              optional :type, **param_def[:optional] if param_def.key? :optional
            end
            get path do
              { type: params[:type] }
            end
          end
        end

        let(:body) do
          {}.tap do |body|
            body[:type] = t[:value] if t.key? :value
          end
        end

        before do
          get path.to_s, **body
        end

        it "returns body #{t[:body]} with status #{t[:rc]}" do
          expect(last_response).to have_attributes(status: eq(t[:rc]), body: eq(t[:body]))
        end
      end
    end
  end

  describe 'lazy evaluation with proc' do
    let(:excepts_model) do
      Class.new do
        class << self
          def excepts
            @excepts ||= %w[invalid-type1 invalid-type2 invalid-type3]
          end

          def add_except(value)
            excepts << value
          end
        end
      end
    end
    let(:app) do
      Class.new(Grape::API) do
        default_format :json

        params do
          requires :type, except_values: -> { ExceptsModel.excepts }
        end
        get '/except_lambda' do
          { type: params[:type] }
        end
      end
    end

    before { stub_const('ExceptsModel', excepts_model) }

    it 'evaluates the proc per-request, not at definition time (e.g. for DB-backed values)' do
      app # instantiate at definition time, before the new except is added
      ExceptsModel.add_except('invalid-type4')
      get('/except_lambda', type: 'invalid-type4')
      expect(last_response).to have_attributes(status: 400, parse_json_body: { 'error' => 'type has a value not allowed' })
    end
  end

  describe 'without a type' do
    let(:app) do
      Class.new(Grape::API) do
        default_format :json

        params do
          optional :port, except_values: [0]
          optional :code, except_values: 400..599
        end
        get do
          params.to_h { |name, value| [name, value] }
        end
      end
    end

    it 'rejects a query value among them' do
      get '/?port=0'
      expect(last_response.status).to eq 400
      expect(last_response.body).to eq({ error: 'port has a value not allowed' }.to_json)
    end

    it 'rejects a query value in a Range of them' do
      get '/?code=404'
      expect(last_response.status).to eq 400
      expect(last_response.body).to eq({ error: 'code has a value not allowed' }.to_json)
    end

    it 'coerces a query value outside them to their class' do
      get '/?port=8080&code=200'
      expect(last_response.status).to eq 200
      expect(last_response.body).to eq({ port: 8080, code: 200 }.to_json)
    end
  end

  describe 'uncommon declarations' do
    def response_to(body, &declaration)
      app = Class.new(Grape::API) do
        format :json
        params(&declaration)
        post('/') { 'ok' }
      end
      Rack::MockRequest.new(app).post('/', input: body.to_json, 'CONTENT_TYPE' => 'application/json')
    end

    it 'rejects a Proc that takes an argument' do
      expect do
        Class.new(Grape::API) { params { optional :a, except_values: ->(val) { val == 1 } } }
      end.to raise_error(ArgumentError, /except_values Proc must have arity of zero/)
    end

    it 'leaves a non-Hash element of an Array param to its own type check' do
      response = response_to(items: [1]) do
        requires :items, type: Array do
          requires :a, except_values: [1]
        end
      end
      expect(response.body).to eq({ error: 'items[0] is invalid, items[0][a] is missing' }.to_json)
    end

    it 'accepts any value when a Proc hands back no list' do
      expect(response_to(a: 1) { optional :a, except_values: -> {} }.status).to eq(201)
    end

    # Excluding nil tells an explicit null apart from a param that was left out.
    context 'when nil is excluded' do
      it 'rejects an explicit null' do
        response = response_to(a: nil) { optional :a, except_values: [nil] }
        expect(response.body).to eq({ error: 'a has a value not allowed' }.to_json)
      end

      it 'does not also reject a required param that was left out' do
        response = response_to({}) { requires :a, except_values: [nil] }
        expect(response.body).to eq({ error: 'a is missing' }.to_json)
      end
    end
  end

  # Range#include? raises TypeError for such a Range unless its bounds are
  # numbers or Times.
  describe 'with a Range that has no beginning or no end' do
    let(:app) do
      Class.new(Grape::API) do
        default_format :json

        params do
          optional :word, type: String, except_values: ('m'..)
          optional :words, type: Array[String], except_values: (..'m')
          optional :day, type: Date, except_values: (Date.new(2026, 1, 1)..)
          optional :lazy, type: String, except_values: -> { 'm'.. }
          optional :count, type: Integer, except_values: (10..)
        end
        get { params.to_h.transform_values(&:to_s) }
      end
    end

    {
      'word=a' => { 'word' => 'a' },
      'words[]=n&words[]=z' => { 'words' => '["n", "z"]' },
      'day=2025-06-01' => { 'day' => '2025-06-01' },
      'lazy=a' => { 'lazy' => 'a' },
      'count=5' => { 'count' => '5' }
    }.each do |query, expected|
      it "accepts #{query}" do
        get "/?#{query}"
        expect(last_response).to have_attributes(status: 200, parse_json_body: expected)
      end
    end

    %w[word=z words[]=n&words[]=a day=2026-06-01 lazy=z count=15].each do |query|
      it "refuses #{query}" do
        get "/?#{query}"
        expect(last_response).to have_attributes(status: 400, parse_json_body: { 'error' => "#{query[/\w+/]} has a value not allowed" })
      end
    end

    it 'refuses a default in the Range when the API is defined' do
      expect do
        Class.new(Grape::API) { params { optional :word, type: String, except_values: ('m'..), default: 'z' } }
      end.to raise_error(Grape::Exceptions::IncompatibleOptionValues)
    end
  end
end
