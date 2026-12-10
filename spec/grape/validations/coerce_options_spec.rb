# frozen_string_literal: true

# Declarations naming the same type share the options their coercion is built
# from, unless something else about it differs.
describe Grape::Validations::CoerceOptions do
  subject(:app) { Class.new(Grape::API) }

  context 'when one declaration has a coercion message and another does not' do
    before do
      app.params do
        requires :a, type: { value: Integer, message: 'must be a whole number' }
        requires :b, type: Integer
      end
      app.get('/') { 'ok' }
    end

    it 'reports each with its own message' do
      get '/', a: 'x', b: 'y'
      expect(last_response.body).to eq('a must be a whole number, b is invalid')
    end
  end

  context 'when one declaration has a coerce_with parser and another does not' do
    let(:doubler) do
      Class.new do
        def self.parse(value)
          Integer(value) * 2
        end
      end
    end

    before do
      parser = doubler
      app.format :json
      app.params do
        requires :doubled, type: Integer, coerce_with: parser
        requires :plain, type: Integer
      end
      app.get('/') { declared(params) }
    end

    it 'coerces each its own way' do
      get '/', doubled: '2', plain: '2'
      expect(JSON.parse(last_response.body)).to eq('doubled' => 4, 'plain' => 2)
    end
  end
end
