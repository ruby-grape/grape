# frozen_string_literal: true

# Declarations with the same allow_blank and fail_fast share the options
# holding them; each still validates the way it says.
describe Grape::Validations::SharedOptions do
  subject(:app) { Class.new(Grape::API) }

  context 'when one declaration allows blank values and another does not' do
    before do
      app.params do
        requires :a, values: %w[x y], allow_blank: true
        requires :b, values: %w[x y]
      end
      app.get('/') { 'ok' }
    end

    it 'rejects the blank value only where it is not allowed' do
      get '/', a: '', b: ''
      expect(last_response.body).to eq('b does not have a valid value')
    end
  end

  context 'when only one declaration of a type fails fast' do
    before do
      app.params do
        requires :one, type: Integer
        requires :two, type: Integer, fail_fast: true
        requires :three, type: Integer
      end
      app.get('/') { 'ok' }
    end

    it 'stops after that one' do
      get '/', one: 'x', two: 'x', three: 'x'
      expect(last_response.body).to eq('one is invalid, two is invalid')
    end
  end
end
