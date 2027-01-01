# frozen_string_literal: true

describe Grape::API do
  describe '.recognize_path' do
    subject { Class.new(described_class) }

    it 'fetches endpoint by given path' do
      subject.get('/foo/:id')
      subject.get('/bar/:id')
      subject.get('/baz/:id')

      actual = subject.recognize_path('/bar/1234').routes[0].origin
      expect(actual).to eq('/bar/:id')
    end

    it 'returns nil if given path does not match with registered routes' do
      subject.get
      expect(subject.recognize_path('/bar/1234')).to be_nil
    end

    context 'when a path matches both a literal and a parameter' do
      it 'recognizes the parameter when declared first' do
        subject.get '/books/:id'
        subject.get '/books/new'

        expect(subject.recognize_path('/books/new').routes.first.origin).to eq('/books/:id')
      end

      it 'recognizes the literal when declared first' do
        subject.get '/books/new'
        subject.get '/books/:id'

        expect(subject.recognize_path('/books/new').routes.first.origin).to eq('/books/new')
      end

      it 'follows declaration order inside a nested resource' do
        subject.resource :authors do
          route_param :author_id do
            get 'books/:id'
            get 'books/new'
          end
        end

        expect(subject.recognize_path('/authors/1/books/new').routes.first.origin).to eq('/authors/:author_id/books/:id')
      end

      it 'does not inherit the routes of a superclass' do
        subject.get '/books/:id'
        child = Class.new(subject) { get '/books/new' }

        expect(child.recognize_path('/books/new').routes.first.origin).to eq('/books/new')
        expect(child.recognize_path('/books/1')).to be_nil
      end

      it 'recognizes a local route before an earlier top-level mount' do
        books = Class.new(described_class) { get '/books/new' }
        subject.mount books
        subject.get '/books/:id'

        expect(subject.recognize_path('/books/new').routes.first.origin).to eq('/books/:id')
      end

      it 'keeps a mount in declaration order inside a resource' do
        books = Class.new(described_class) { get '/new' }
        subject.resource :books do
          mount books
          get ':id'
        end

        expect(subject.recognize_path('/books/new').routes.first.origin).to eq('/books/new')
      end

      it 'tries mounted APIs in mount order' do
        subject.mount Class.new(described_class) { get '/books/:id' }
        subject.mount Class.new(described_class) { get '/books/new' }

        expect(subject.recognize_path('/books/new').routes.first.origin).to eq('/books/:id')
      end
    end

    context 'when parametrized route with type specified together with a static route' do
      subject do
        Class.new(described_class) do
          resource :books do
            route_param :id, type: Integer do
              get

              resource :loans do
                route_param :loan_id, type: Integer do
                  get
                end

                resource :print do
                  post
                end
              end
            end

            resource :share do
              post
            end
          end
        end
      end

      it 'recognizes the static route when the parameter does not match with the specified type' do
        actual = subject.recognize_path('/books/share').routes[0].origin
        expect(actual).to eq('/books/share')
      end

      it 'does not recognize any endpoint when there is not other endpoint that matches with the requested path' do
        actual = subject.recognize_path('/books/other')
        expect(actual).to be_nil
      end

      it 'recognizes the parametrized route when the parameter matches with the specified type' do
        actual = subject.recognize_path('/books/1').routes[0].origin
        expect(actual).to eq('/books/:id')
      end

      it 'recognizes the static nested route when the parameter does not match with the specified type' do
        actual = subject.recognize_path('/books/1/loans/print').routes[0].origin
        expect(actual).to eq('/books/:id/loans/print')
      end

      it 'recognizes the nested parametrized route when the parameter matches with the specified type' do
        actual = subject.recognize_path('/books/1/loans/33').routes[0].origin
        expect(actual).to eq('/books/:id/loans/:loan_id')
      end
    end
  end
end
