# frozen_string_literal: true

# Grape shares one of its validators between the declarations that make it
# alike, and runs it in the scope of each.
describe Grape::Validations::ScopedValidator do
  subject(:app) { Class.new(Grape::API) }

  def post_json(path, body)
    post path, body.to_json, 'CONTENT_TYPE' => 'application/json'
  end

  context 'when one declaration is made at the root, in a Hash and in an Array' do
    before do
      app.params do
        requires :name, type: String
        requires :user, type: Hash do
          requires :name, type: String
        end
        requires :items, type: Array do
          requires :name, type: String
        end
      end
      app.post('/') { 'ok' }
    end

    it 'names each param in its own scope' do
      post_json '/', user: { age: 1 }, items: [{ name: 'a' }, { age: 2 }]
      expect(last_response.body).to eq('name is missing, user[name] is missing, items[1][name] is missing')
    end
  end

  context 'when two endpoints make one declaration in different scopes' do
    before do
      app.params { requires :id, type: Integer }
      app.get('/top') { 'top' }
      app.params do
        requires :thing, type: Hash do
          requires :id, type: Integer
        end
      end
      app.post('/nested') { 'nested' }
    end

    it 'names it at the root for one' do
      get '/top', id: 'x'
      expect(last_response.body).to eq('id is invalid')
    end

    it 'names it in the Hash for the other' do
      post_json '/nested', thing: { id: 'x' }
      expect(last_response.body).to eq('thing[id] is invalid')
    end
  end

  context 'when one declaration depends on another param in one endpoint and not in another' do
    before do
      app.params do
        optional :kind, type: String
        given :kind do
          requires :id, type: Integer
        end
      end
      app.get('/given') { 'given' }
      app.params { requires :id, type: Integer }
      app.get('/always') { 'always' }
    end

    it 'leaves it alone where the dependency is not met' do
      get '/given'
      expect(last_response.status).to eq(200)
    end

    it 'validates it where it does not depend on one' do
      get '/always'
      expect(last_response.body).to eq('id is missing')
    end
  end

  context 'when one group rule is declared at the root and in an Array' do
    before do
      app.params do
        optional :a
        optional :b
        mutually_exclusive :a, :b
        optional :items, type: Array do
          optional :a
          optional :b
          mutually_exclusive :a, :b
        end
      end
      app.post('/') { 'ok' }
    end

    it 'names the params of each in its own scope' do
      post_json '/', a: 1, b: 2, items: [{ a: 1 }, { a: 1, b: 2 }]
      expect(last_response.body).to eq('a, b are mutually exclusive, items[1][a], items[1][b] are mutually exclusive')
    end
  end
end
