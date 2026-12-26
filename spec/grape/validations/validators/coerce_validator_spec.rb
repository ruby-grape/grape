# frozen_string_literal: true

describe Grape::Validations::Validators::CoerceValidator do
  subject { Class.new(Grape::API) }

  let(:app) { subject }

  describe 'coerce' do
    let(:secure_uri_only) do
      Class.new do
        def self.parse(value)
          URI.parse(value)
        end

        def self.parsed?(value)
          value.is_a? URI::HTTPS
        end
      end
    end

    it 'calls helpers on the current endpoint when coercing a parameter' do
      subject.helpers do
        def optional
          'prefix'
        end

        def process_query(query)
          "#{optional}-#{headers['X-Source']}-#{query.strip}"
        end
      end
      subject.params do
        optional :query, type: String, coerce_with: ->(query) { process_query(query) }
      end
      subject.get('/') { params[:query] }

      get '/', { query: ' cats ' }, 'HTTP_X_SOURCE' => 'first'
      expect(last_response).to have_attributes(status: 200, body: 'prefix-first-cats')
      get '/', { query: ' dogs ' }, 'HTTP_X_SOURCE' => 'second'
      expect(last_response).to have_attributes(status: 200, body: 'prefix-second-dogs')
    end

    it 'keeps the response from a helper that halts coercion' do
      statuses = []
      subject.format :json
      subject.helpers do
        def find_thing(id)
          error!('not found', 404) unless id == '1'
          id
        end
      end
      subject.params do
        requires :id, type: String, coerce_with: ->(id) { find_thing(id) }
      end
      subject.finally { statuses << status }
      subject.get('/') { { id: params[:id] } }

      get '/', id: '2'
      expect(last_response).to have_attributes(status: 404, parse_json_body: { 'error' => 'not found' })
      expect(statuses).to eq([404])
    end

    context 'i18n' do
      before do
        I18n.available_locales = %i[en zh-CN]
        zh_cn = { grape: { errors: { format: '%<attributes>s%<message>s',
                                     attributes: { age: '年龄' },
                                     messages: { coerce: '格式不正确' } } } }
        I18n.backend.store_translations(:'zh-CN', zh_cn)
      end

      after do
        I18n.available_locales = %i[en]
        I18n.reload!
      end

      it 'i18n error on malformed input' do
        subject.params do
          requires :age, type: Integer
        end
        subject.get '/single' do
          'int works'
        end

        I18n.with_locale(:'zh-CN') { get '/single', age: '43a' }
        expect(last_response).to have_attributes(status: 400, body: '年龄格式不正确')
      end

      context 'when the locale has no translation for the message' do
        before { I18n.available_locales = %i[en pt-BR] }

        it 'gives an english fallback error' do
          subject.params do
            requires :age, type: Integer
          end
          subject.get '/single' do
            'int works'
          end

          I18n.with_locale(:'pt-BR') { get '/single', age: '43a' }
          expect(last_response).to have_attributes(status: 400, body: 'age is invalid')
        end
      end
    end

    context 'with a custom validation message' do
      it 'errors on malformed input' do
        subject.params do
          requires :int, type: { value: Integer, message: 'type cast is invalid' }
        end
        subject.get '/single' do
          'int works'
        end

        get '/single', int: '43a'
        expect(last_response).to have_attributes(status: 400, body: 'int type cast is invalid')

        get '/single', int: '43'
        expect(last_response).to have_attributes(status: 200, body: 'int works')
      end

      # +coerce:+ takes the same { value:, message: } form as +type:+.
      context 'given with coerce:' do
        it 'errors on malformed input with the message' do
          subject.params do
            requires :int, coerce: { value: Integer, message: 'type cast is invalid' }
          end
          subject.get('/single') { 'int works' }

          get '/single', int: '43a'
          expect(last_response.body).to eq('int type cast is invalid')
        end

        it 'lets coerce_message: take precedence' do
          subject.params do
            requires :int, coerce: { value: Integer, message: 'ignored' }, coerce_message: 'type cast is invalid'
          end
          subject.get('/single') { 'int works' }

          get '/single', int: '43a'
          expect(last_response.body).to eq('int type cast is invalid')
        end

        it 'checks values: against the value, not the Hash' do
          expect do
            subject.params do
              requires :int, coerce: { value: Integer, message: 'type cast is invalid' }, values: [1, 5]
            end
          end.not_to raise_error
        end
      end

      context 'on custom coercion rules' do
        before do
          subject.params do
            requires :a, types: { value: [Grape::API::Boolean, String], message: 'type cast is invalid' }, coerce_with: (lambda do |val|
              case val
              when 'yup'
                true
              when 'false'
                0
              else
                val
              end
            end)
          end
          subject.get '/' do
            params[:a].class.to_s
          end
        end

        it 'respects :coerce_with' do
          get '/', a: 'yup'

          expect(last_response).to have_attributes(status: 200, body: 'TrueClass')
        end

        it 'still validates type' do
          get '/', a: 'false'
          expect(last_response).to have_attributes(status: 400, body: 'a type cast is invalid')
        end

        it 'performs no additional coercion' do
          get '/', a: 'true'
          expect(last_response).to have_attributes(status: 200, body: 'String')
        end
      end
    end

    it 'error on malformed input' do
      subject.params do
        requires :int, type: Integer
      end
      subject.get '/single' do
        'int works'
      end

      get '/single', int: '43a'
      expect(last_response).to have_attributes(status: 400, body: 'int is invalid')

      get '/single', int: '43'
      expect(last_response).to have_attributes(status: 200, body: 'int works')
    end

    it 'error on malformed input (Array)' do
      subject.params do
        requires :ids, type: Array[Integer]
      end
      subject.get '/array' do
        'array int works'
      end

      get 'array', ids: %w[1 2 az]
      expect(last_response).to have_attributes(status: 400, body: 'ids is invalid')

      get 'array', ids: %w[1 2 890]
      expect(last_response).to have_attributes(status: 200, body: 'array int works')
    end

    context 'coerces' do
      context 'json' do
        let(:headers) { { 'CONTENT_TYPE' => 'application/json', 'ACCEPT' => 'application/json' } }

        it 'BigDecimal' do
          subject.params do
            requires :bigdecimal, type: BigDecimal
          end
          subject.post '/bigdecimal' do
            "#{params[:bigdecimal].class} #{params[:bigdecimal].to_f}"
          end

          post '/bigdecimal', { bigdecimal: 45.1 }.to_json, headers
          expect(last_response).to have_attributes(status: 201, body: 'BigDecimal 45.1')
        end

        it 'Grape::API::Boolean' do
          subject.params do
            requires :boolean, type: Grape::API::Boolean
          end
          subject.post '/boolean' do
            params[:boolean]
          end

          post '/boolean', { boolean: 'true' }.to_json, headers
          expect(last_response).to have_attributes(status: 201, body: 'true')
        end

        context 'a number with a fractional part' do
          before do
            subject.format :json
            subject.params do
              optional :int, type: Integer
              optional :ints, type: Array[Integer]
              optional :number, types: [Integer, Float]
            end
            subject.post '/numbers' do
              { int: params[:int], ints: params[:ints], number: params[:number] }
            end
          end

          it 'is not an Integer' do
            post '/numbers', { int: 2.99 }.to_json, headers
            expect(last_response).to have_attributes(status: 400, parse_json_body: { 'error' => 'int is invalid' })
          end

          it 'is not an Integer element' do
            post '/numbers', { ints: [1, -0.5] }.to_json, headers
            expect(last_response).to have_attributes(status: 400, parse_json_body: { 'error' => 'ints is invalid' })
          end

          it 'is left to the next of multiple types' do
            post '/numbers', { number: 2.99 }.to_json, headers
            expect(last_response).to have_attributes(status: 201, parse_json_body: { 'int' => nil, 'ints' => nil, 'number' => 2.99 })
          end

          it 'is an Integer when the number is whole' do
            post '/numbers', { int: 1.0, ints: [2.0], number: 3.0 }.to_json, headers
            expect(last_response).to have_attributes(status: 201, parse_json_body: { 'int' => 1, 'ints' => [2], 'number' => 3 })
          end
        end

        context 'a number with a fractional part for a Numeric' do
          before do
            subject.format :json
            subject.params do
              optional :number, type: Numeric
              optional :numbers, type: Array[Numeric]
            end
            subject.post '/numerics' do
              { number: params[:number], numbers: params[:numbers] }
            end
          end

          it 'is kept as it is' do
            post '/numerics', { number: 2.99, numbers: [1, -0.5] }.to_json, headers
            expect(last_response).to be_created
            expect(last_response.body).to eq({ number: 2.99, numbers: [1, -0.5] }.to_json)
          end

          it 'is an Integer when the number is whole' do
            post '/numerics', { number: 1.0, numbers: [2.0] }.to_json, headers
            expect(last_response).to be_created
            expect(last_response.body).to eq({ number: 1, numbers: [2] }.to_json)
          end
        end
      end

      it 'BigDecimal' do
        subject.params do
          requires :bigdecimal, coerce: BigDecimal
        end
        subject.get '/bigdecimal' do
          params[:bigdecimal].class
        end

        get '/bigdecimal', bigdecimal: '45'
        expect(last_response).to have_attributes(status: 200, body: 'BigDecimal')
      end

      it 'Integer' do
        subject.params do
          requires :int, coerce: Integer
        end
        subject.get '/int' do
          params[:int].class
        end

        get '/int', int: '45'
        expect(last_response).to have_attributes(status: 200, body: eq(integer_class_name))
      end

      it 'String' do
        subject.params do
          requires :string, coerce: String
        end
        subject.get '/string' do
          params[:string].class
        end

        get '/string', string: 45
        expect(last_response).to have_attributes(status: 200, body: 'String')

        get '/string', string: nil
        expect(last_response).to have_attributes(status: 200, body: 'NilClass')
      end

      context 'a custom type' do
        it 'coerces the given value' do
          context = self
          subject.params do
            requires :uri, coerce: context.secure_uri_only
          end
          subject.get '/secure_uri' do
            params[:uri].class
          end

          get 'secure_uri', uri: 'https://www.example.com'

          expect(last_response).to have_attributes(status: 200, body: 'URI::HTTPS')

          get 'secure_uri', uri: 'http://www.example.com'

          expect(last_response).to have_attributes(status: 400, body: 'uri is invalid')
        end

        context 'returning the InvalidValue instance when invalid' do
          let(:custom_type) do
            Class.new do
              def self.parse(_val)
                Grape::Validations::Types::InvalidValue.new('must be unique')
              end
            end
          end

          it 'uses a custom message added to the invalid value' do
            type = custom_type

            subject.params do
              requires :name, type:
            end
            subject.get '/whatever' do
              params[:name].class
            end

            get 'whatever', name: 'Bob'

            expect(last_response).to have_attributes(status: 400, body: 'name must be unique')
          end

          it 'uses the message given with the type over it' do
            type = custom_type

            subject.params do
              requires :name, type: { value: type, message: 'is taken' }
            end
            subject.get('/whatever') { 'ok' }

            get 'whatever', name: 'Bob'

            expect(last_response).to have_attributes(status: 400, body: 'name is taken')
          end
        end

        context 'with coerce_with on a Hash or a collection' do
          [Hash, Array, Set].each do |type|
            it "uses the message an InvalidValue carries for #{type}" do
              subject.params do
                requires :name, type:, coerce_with: ->(_val) { Grape::Validations::Types::InvalidValue.new('must be unique') }
              end
              subject.get('/whatever') { 'ok' }

              get 'whatever', name: 'Bob'
              expect(last_response).to have_attributes(status: 400, body: 'name must be unique')
            end

            it "rejects nil for #{type}" do
              subject.params do
                requires :name, type:, coerce_with: ->(_val) {}
              end
              subject.get('/whatever') { 'ok' }

              get 'whatever', name: 'Bob'
              expect(last_response).to have_attributes(status: 400, body: 'name is invalid')
            end
          end
        end
      end

      context 'Array' do
        it 'Array of Integers' do
          subject.params do
            requires :arry, coerce: Array[Integer]
          end
          subject.get '/array' do
            params[:arry][0].class
          end

          get '/array', arry: %w[1 2 3]
          expect(last_response).to have_attributes(status: 200, body: eq(integer_class_name))
        end

        it 'Array of Bools' do
          subject.params do
            requires :arry, coerce: Array[Grape::API::Boolean]
          end
          subject.get '/array' do
            params[:arry][0].class
          end

          get 'array', arry: [1, 0]
          expect(last_response).to have_attributes(status: 200, body: 'TrueClass')
        end

        it 'Array of type implementing parse' do
          subject.params do
            requires :uri, type: Array[URI]
          end
          subject.get '/uri_array' do
            params[:uri][0].class
          end
          get 'uri_array', uri: ['http://www.google.com']
          expect(last_response).to have_attributes(status: 200, body: 'URI::HTTP')
        end

        it 'Set of type implementing parse' do
          subject.params do
            requires :uri, type: Set[URI]
          end
          subject.get '/uri_array' do
            "#{params[:uri].class},#{params[:uri].first.class},#{params[:uri].size}"
          end
          get 'uri_array', uri: Array.new(2) { 'http://www.example.com' }
          expect(last_response).to have_attributes(status: 200, body: 'Set,URI::HTTP,1')
        end

        it 'rejects a hash for a collection of a custom type' do
          custom_type = Class.new do
            def self.parse(value) = "#{value}haha"
            def self.parsed?(value) = value.is_a?(String)
          end
          subject.params do
            optional :a, type: Array[custom_type]
          end
          subject.get('/') { 'ok' }

          get '/', a: { b: '1' }
          expect(last_response.status).to eq(400)
        end

        it 'Array of a custom type' do
          context = self
          subject.params do
            requires :uri, type: Array[context.secure_uri_only]
          end
          subject.get '/secure_uris' do
            params[:uri].first.class
          end
          get 'secure_uris', uri: ['https://www.example.com']
          expect(last_response).to have_attributes(status: 200, body: 'URI::HTTPS')
          get 'secure_uris', uri: ['https://www.example.com', 'http://www.example.com']
          expect(last_response).to have_attributes(status: 400, body: 'uri is invalid')
        end
      end

      context 'Set' do
        it 'Set of Integers' do
          subject.params do
            requires :set, coerce: Set[Integer]
          end
          subject.get '/set' do
            params[:set].first.class
          end

          get '/set', set: Set.new([1, 2, 3, 4]).to_a
          expect(last_response).to have_attributes(status: 200, body: eq(integer_class_name))
        end

        it 'Set of Bools' do
          subject.params do
            requires :set, coerce: Set[Grape::API::Boolean]
          end
          subject.get '/set' do
            params[:set].first.class
          end

          get '/set', set: Set.new([1, 0]).to_a
          expect(last_response).to have_attributes(status: 200, body: 'TrueClass')
        end
      end

      it 'Grape::API::Boolean' do
        subject.params do
          requires :boolean, type: Grape::API::Boolean
        end
        subject.get '/boolean' do
          params[:boolean].class
        end

        get '/boolean', boolean: 1
        expect(last_response).to have_attributes(status: 200, body: 'TrueClass')
      end

      context 'File' do
        let(:file) { Rack::Test::UploadedFile.new(__FILE__) }
        let(:filename) { File.basename(__FILE__).to_s }

        it 'Rack::Multipart::UploadedFile' do
          subject.params do
            requires :file, type: Rack::Multipart::UploadedFile
          end
          subject.post '/upload' do
            params[:file][:filename]
          end

          post('/upload', file:)
          expect(last_response).to have_attributes(status: 201, body: eq(filename))

          post '/upload', file: 'not a file'
          expect(last_response).to have_attributes(status: 400, body: 'file is invalid')
        end

        it 'File' do
          subject.params do
            requires :file, coerce: File
          end
          subject.post '/upload' do
            params[:file][:filename]
          end

          post('/upload', file:)
          expect(last_response).to have_attributes(status: 201, body: eq(filename))

          post '/upload', file: 'not a file'
          expect(last_response).to have_attributes(status: 400, body: 'file is invalid')

          post '/upload', file: { filename: 'fake file', tempfile: '/etc/passwd' }
          expect(last_response).to have_attributes(status: 400, body: 'file is invalid')
        end

        it 'collection' do
          subject.params do
            requires :files, type: Array[File]
          end
          subject.post '/upload' do
            params[:files].first[:filename]
          end

          post '/upload', files: [file]
          expect(last_response).to have_attributes(status: 201, body: eq(filename))
        end
      end

      it 'Nests integers' do
        subject.params do
          requires :integers, type: Hash do
            requires :int, coerce: Integer
          end
        end
        subject.get '/int' do
          params[:integers][:int].class
        end

        get '/int', integers: { int: '45' }
        expect(last_response).to have_attributes(status: 200, body: eq(integer_class_name))
      end

      context 'nil values' do
        context 'primitive types' do
          Grape::Validations::Types::PRIMITIVES.each do |type|
            it 'respects the nil value' do
              subject.params do
                requires :param, type:
              end
              subject.get '/nil_value' do
                params[:param].class
              end

              get '/nil_value', param: nil
              expect(last_response).to have_attributes(status: 200, body: 'NilClass')
            end
          end
        end

        context 'structures types' do
          Grape::Validations::Types::STRUCTURES.each do |type|
            it 'respects the nil value' do
              subject.params do
                requires :param, type:
              end
              subject.get '/nil_value' do
                params[:param].class
              end

              get '/nil_value', param: nil
              expect(last_response).to have_attributes(status: 200, body: 'NilClass')
            end
          end
        end

        context 'special types' do
          Grape::Validations::Types::SPECIAL.each_key do |type|
            it 'respects the nil value' do
              subject.params do
                requires :param, type:
              end
              subject.get '/nil_value' do
                params[:param].class
              end

              get '/nil_value', param: nil
              expect(last_response).to have_attributes(status: 200, body: 'NilClass')
            end
          end

          context 'variant-member-type collections' do
            [
              Array[Integer, String],
              [Integer, String, Array[Integer, String]]
            ].each do |type|
              it 'respects the nil value' do
                subject.params do
                  requires :param, type:
                end
                subject.get '/nil_value' do
                  params[:param].class
                end

                get '/nil_value', param: nil
                expect(last_response).to have_attributes(status: 200, body: 'NilClass')
              end
            end
          end
        end
      end

      context 'empty string' do
        context 'primitive types' do
          (Grape::Validations::Types::PRIMITIVES - [String]).each do |type|
            it "is coerced to nil for type #{type}" do
              subject.params do
                requires :param, type:
              end
              subject.get '/empty_string' do
                params[:param].class
              end

              get '/empty_string', param: ''
              expect(last_response).to have_attributes(status: 200, body: 'NilClass')
            end
          end

          it 'is not coerced to nil for type String' do
            subject.params do
              requires :param, type: String
            end
            subject.get '/empty_string' do
              params[:param].class
            end

            get '/empty_string', param: ''
            expect(last_response).to have_attributes(status: 200, body: 'String')
          end
        end

        context 'structures types' do
          (Grape::Validations::Types::STRUCTURES - [Hash]).each do |type|
            it "is coerced to nil for type #{type}" do
              subject.params do
                requires :param, type:
              end
              subject.get '/empty_string' do
                params[:param].class
              end

              get '/empty_string', param: ''
              expect(last_response).to have_attributes(status: 200, body: 'NilClass')
            end
          end
        end

        context 'special types' do
          (Grape::Validations::Types::SPECIAL.keys - [File, Rack::Multipart::UploadedFile]).each do |type|
            it "is coerced to nil for type #{type}" do
              subject.params do
                requires :param, type:
              end
              subject.get '/empty_string' do
                params[:param].class
              end

              get '/empty_string', param: ''
              expect(last_response).to have_attributes(status: 200, body: 'NilClass')
            end
          end

          context 'variant-member-type collections' do
            [
              Array[Integer, String],
              [Integer, String, Array[Integer, String]]
            ].each do |type|
              it "is coerced to nil for type #{type}" do
                subject.params do
                  requires :param, type:
                end
                subject.get '/empty_string' do
                  params[:param].class
                end

                get '/empty_string', param: ''
                expect(last_response).to have_attributes(status: 200, body: 'NilClass')
              end
            end
          end
        end
      end
    end

    context 'when a required param is left out' do
      before do
        subject.params do
          requires :ids, type: Array[Integer], coerce_with: ->(val) { val.split(',').map(&:to_i) }
          requires :tags, type: Set[String]
          optional :items, type: Array do
            requires :n, type: Integer, coerce_with: ->(val) { Integer(val.strip) }
          end
        end
        subject.post('/') { 'ok' }
      end

      it 'reports it missing, without coercing it' do
        post '/', {}.to_json, 'CONTENT_TYPE' => 'application/json'
        expect(last_response).to have_attributes(status: 400, body: 'ids is missing, tags is missing')
      end

      it 'reports one left out of an element missing, without coercing it' do
        post '/', { ids: '1', tags: ['a'], items: [{ n: ' 3' }, {}] }.to_json, 'CONTENT_TYPE' => 'application/json'
        expect(last_response).to have_attributes(status: 400, body: 'items[1][n] is missing')
      end

      it 'coerces one sent as null' do
        post '/', { ids: '1', tags: nil }.to_json, 'CONTENT_TYPE' => 'application/json'
        expect(last_response).to have_attributes(status: 400, body: 'tags is invalid')
      end
    end

    context 'using coerce_with' do
      it 'parses parameters with Array type' do
        subject.params do
          requires :values, type: Array, coerce_with: ->(val) { val.split(/\s+/).map(&:to_i) }
        end
        subject.get '/ints' do
          params[:values]
        end

        get '/ints', values: '1 2 3 4'
        expect(last_response).to have_attributes(status: 200, parse_json_body: [1, 2, 3, 4])

        get '/ints', values: 'a b c d'
        expect(last_response).to have_attributes(status: 200, parse_json_body: [0, 0, 0, 0])
      end

      it 'parses parameters with Array[String] type' do
        subject.params do
          requires :values, type: Array[String], coerce_with: ->(val) { val.split(/\s+/) }
        end
        subject.get '/strings' do
          params[:values]
        end

        get '/strings', values: '1 2 3 4'
        expect(last_response).to have_attributes(status: 200, parse_json_body: %w[1 2 3 4])

        get '/strings', values: 'a b c d'
        expect(last_response).to have_attributes(status: 200, parse_json_body: %w[a b c d])
      end

      it 'parses parameters with Array[Array[String]] type and coerce_with' do
        subject.params do
          requires :values, type: Array[Array[String]], coerce_with: ->(val) { val.is_a?(String) ? [val.split(',').map(&:strip)] : val }
        end
        subject.post '/coerce_nested_strings' do
          params[:values]
        end

        post '/coerce_nested_strings', { values: 'a,b,c,d' }.to_json, 'CONTENT_TYPE' => 'application/json'
        expect(last_response).to have_attributes(status: 201, parse_json_body: [%w[a b c d]])

        post '/coerce_nested_strings', { values: [%w[a c], %w[b]] }.to_json, 'CONTENT_TYPE' => 'application/json'
        expect(last_response).to have_attributes(status: 201, parse_json_body: [%w[a c], %w[b]])

        post '/coerce_nested_strings', { values: [[]] }.to_json, 'CONTENT_TYPE' => 'application/json'
        expect(last_response).to have_attributes(status: 201, parse_json_body: [[]])

        post '/coerce_nested_strings', { values: [['a', { bar: 0 }], ['b']] }.to_json, 'CONTENT_TYPE' => 'application/json'
        expect(last_response).to be_bad_request
      end

      it 'parses parameters with Array[Integer] type' do
        subject.params do
          requires :values, type: Array[Integer], coerce_with: ->(val) { val.split(/\s+/).map(&:to_i) }
        end
        subject.get '/ints' do
          params[:values]
        end

        get '/ints', values: '1 2 3 4'
        expect(last_response).to have_attributes(status: 200, parse_json_body: [1, 2, 3, 4])

        get '/ints', values: 'a b c d'
        expect(last_response).to have_attributes(status: 200, parse_json_body: [0, 0, 0, 0])
      end

      # What a type parses to need not be an instance of it: its own check
      # tells, for each item as for a single value.
      it "checks each item of a collection with a custom type's own check" do
        uri_type = secure_uri_only
        to_uris = ->(val) { val.split(',').map { |uri| URI.parse(uri) } }
        subject.params do
          optional :uris, type: Array[uri_type], coerce_with: to_uris
          optional :unique, type: Set[uri_type], coerce_with: ->(val) { to_uris.call(val).to_set }
          optional :nested, type: Array[Array[uri_type]], coerce_with: ->(val) { [to_uris.call(val)] }
        end
        subject.get('/uris') { params.values.first.to_a.flatten.map(&:host) }

        %w[uris unique nested].each do |name|
          get '/uris', name => 'https://a.example,https://b.example'
          expect(last_response).to have_attributes(status: 200, parse_json_body: %w[a.example b.example])

          get '/uris', name => 'https://a.example,http://b.example'
          expect(last_response).to have_attributes(status: 400, body: "#{name} is invalid")
        end
      end

      it 'checks an item by its class when its type declares no check, even one that can be called' do
        color = Class.new do
          def self.call(_value) = true
        end
        subject.params do
          requires :colors, type: Array[color], coerce_with: ->(val) { val == 'new' ? [color.new] : [val] }
        end
        subject.get('/colors') { params[:colors].size }

        get '/colors', colors: 'new'
        expect(last_response).to have_attributes(status: 200, body: '1')

        get '/colors', colors: 'red'
        expect(last_response).to have_attributes(status: 400, body: 'colors is invalid')
      end

      it 'accepts true and false for a Boolean' do
        subject.params do
          optional :on, type: Grape::API::Boolean, coerce_with: ->(val) { { 'yes' => true, 'no' => false }.fetch(val, val) }
          optional :flags, type: Array[Grape::API::Boolean], coerce_with: ->(val) { val.split(',').map { |flag| flag == 'yes' } }
        end
        subject.get('/flags') { params.values.first }

        get '/flags', on: 'yes'
        expect(last_response).to have_attributes(status: 200, parse_json_body: true)

        get '/flags', on: 'no'
        expect(last_response).to have_attributes(status: 200, parse_json_body: false)

        get '/flags', on: 'maybe'
        expect(last_response).to have_attributes(status: 400, body: 'on is invalid')

        get '/flags', flags: 'yes,no'
        expect(last_response).to have_attributes(status: 200, parse_json_body: [true, false])
      end

      it 'parses parameters even if type is valid' do
        subject.params do
          requires :values, type: Array, coerce_with: ->(array) { array.map { |val| val.to_i + 1 } }
        end
        subject.get '/ints' do
          params[:values]
        end

        get '/ints', values: [1, 2, 3, 4]
        expect(last_response).to have_attributes(status: 200, parse_json_body: [2, 3, 4, 5])

        get '/ints', values: %w[a b c d]
        expect(last_response).to have_attributes(status: 200, parse_json_body: [1, 1, 1, 1])
      end

      context 'Array type and coerce_with should' do
        before do
          subject.params do
            optional :arr, type: Array, coerce_with: (lambda do |val|
              if val.nil?
                []
              else
                val
              end
            end)
          end
          subject.get '/' do
            params[:arr].class.to_s
          end
        end

        it 'coerce nil value to array' do
          get '/', arr: nil

          expect(last_response).to have_attributes(status: 200, body: 'Array')
        end

        it 'not coerce missing field' do
          get '/'

          expect(last_response).to have_attributes(status: 200, body: 'NilClass')
        end

        it 'coerce array as array' do
          get '/', arr: []

          expect(last_response).to have_attributes(status: 200, body: 'Array')
        end
      end

      it 'uses parse where available' do
        subject.params do
          requires :ints, type: Array, coerce_with: JSON do
            requires :i, type: Integer
            requires :j
          end
        end
        subject.get '/ints' do
          ints = params[:ints].first
          'coercion works' if ints[:i] == 1 && ints[:j] == '2'
        end

        get '/ints', ints: [{ i: 1, j: '2' }]
        expect(last_response).to have_attributes(status: 400, body: 'ints is invalid')

        get '/ints', ints: '{"i":1,"j":"2"}'
        expect(last_response).to have_attributes(status: 400, body: 'ints is invalid')

        get '/ints', ints: '[{"i":"1","j":"2"}]'
        expect(last_response).to have_attributes(status: 200, body: 'coercion works')
      end

      it 'accepts any callable' do
        subject.params do
          requires :ints, type: Hash, coerce_with: JSON.method(:parse) do
            requires :int, type: Integer, coerce_with: ->(val) { val == 'three' ? 3 : val }
          end
        end
        subject.get '/ints' do
          params[:ints][:int]
        end

        get '/ints', ints: '{"int":"3"}'
        expect(last_response).to have_attributes(status: 400, body: 'ints[int] is invalid')

        get '/ints', ints: '{"int":"three"}'
        expect(last_response).to have_attributes(status: 200, body: '3')

        get '/ints', ints: '{"int":3}'
        expect(last_response).to have_attributes(status: 200, body: '3')
      end

      context 'Integer type and coerce_with should' do
        before do
          subject.params do
            optional :int, type: Integer, coerce_with: (lambda do |val|
              if val.nil?
                0
              else
                val.to_i
              end
            end)
          end
          subject.get '/' do
            params[:int].class.to_s
          end
        end

        it 'coerce nil value to integer' do
          get '/', int: nil

          expect(last_response).to have_attributes(status: 200, body: 'Integer')
        end

        it 'not coerce missing field' do
          get '/'

          expect(last_response).to have_attributes(status: 200, body: 'NilClass')
        end

        it 'coerce integer as integer' do
          get '/', int: 1

          expect(last_response).to have_attributes(status: 200, body: 'Integer')
        end
      end

      context 'Integer type and coerce_with potentially returning nil' do
        before do
          subject.params do
            requires :int, type: Integer, coerce_with: (lambda do |val|
              case val
              when '0'
                nil
              when /^-?\d+$/
                val.to_i
              else
                val
              end
            end)
          end
          subject.get '/' do
            params[:int].class.to_s
          end
        end

        it 'accepts value that coerces to nil' do
          get '/', int: '0'

          expect(last_response).to have_attributes(status: 200, body: 'NilClass')
        end

        it 'coerces to Integer' do
          get '/', int: '1'

          expect(last_response).to have_attributes(status: 200, body: 'Integer')
        end

        it 'returns invalid value if coercion returns a wrong type' do
          get '/', int: 'lol'

          expect(last_response).to have_attributes(status: 400, body: 'int is invalid')
        end
      end

      # A callable in place of a type checks the coerced value.
      context 'a callable type and coerce_with' do
        before do
          subject.params do
            requires :int, type: ->(val) { val.is_a?(Integer) && val.even? }, coerce_with: ->(val) { Integer(val) }
          end
          subject.get '/' do
            params[:int].inspect
          end
        end

        it 'accepts a value the callable accepts' do
          get '/', int: '4'

          expect(last_response).to have_attributes(status: 200, body: '4')
        end

        it 'rejects a value the callable rejects' do
          get '/', int: '3'

          expect(last_response).to have_attributes(status: 400, body: 'int is invalid')
        end
      end

      it 'must be supplied with :type or :coerce' do
        expect do
          subject.params do
            requires :ints, coerce_with: JSON
          end
        end.to raise_error(ArgumentError)
      end
    end

    context 'first-class JSON' do
      it 'parses objects, hashes, and arrays' do
        subject.params do
          requires :splines, type: JSON do
            requires :x, type: Integer, values: [1, 2, 3]
            optional :ints, type: Array[Integer]
            optional :obj, type: Hash do
              optional :y
            end
          end
        end
        subject.get '/' do
          if params[:splines].is_a? Hash
            params[:splines][:obj][:y]
          elsif params[:splines].any? { |s| s.key? :obj }
            'arrays work'
          end
        end

        get '/', splines: '{"x":1,"ints":[1,2,3],"obj":{"y":"woof"}}'
        expect(last_response).to have_attributes(status: 200, body: 'woof')

        get '/', splines: { x: 1, ints: [1, 2, 3], obj: { y: 'woof' } }
        expect(last_response).to have_attributes(status: 200, body: 'woof')

        get '/', splines: '[{"x":2,"ints":[]},{"x":3,"ints":[4],"obj":{"y":"quack"}}]'
        expect(last_response).to have_attributes(status: 200, body: 'arrays work')

        get '/', splines: [{ x: 2, ints: [5] }, { x: 3, ints: [4], obj: { y: 'quack' } }]
        expect(last_response).to have_attributes(status: 200, body: 'arrays work')

        get '/', splines: '{"x":4,"ints":[2]}'
        expect(last_response).to have_attributes(status: 400, body: 'splines[x] does not have a valid value')

        get '/', splines: { x: 4, ints: [2] }
        expect(last_response).to have_attributes(status: 400, body: 'splines[x] does not have a valid value')

        get '/', splines: '[{"x":1,"ints":[]},{"x":4,"ints":[]}]'
        expect(last_response).to have_attributes(status: 400, body: 'splines[x] does not have a valid value')

        get '/', splines: [{ x: 1, ints: [5] }, { x: 4, ints: [6] }]
        expect(last_response).to have_attributes(status: 400, body: 'splines[x] does not have a valid value')
      end

      it 'works when declared optional' do
        subject.params do
          optional :splines, type: JSON do
            requires :x, type: Integer, values: [1, 2, 3]
            optional :ints, type: Array[Integer]
            optional :obj, type: Hash do
              optional :y
            end
          end
        end
        subject.get '/' do
          if params[:splines].is_a? Hash
            params[:splines][:obj][:y]
          elsif params[:splines].any? { |s| s.key? :obj }
            'arrays work'
          end
        end

        get '/', splines: '{"x":1,"ints":[1,2,3],"obj":{"y":"woof"}}'
        expect(last_response).to have_attributes(status: 200, body: 'woof')

        get '/', splines: '[{"x":2,"ints":[]},{"x":3,"ints":[4],"obj":{"y":"quack"}}]'
        expect(last_response).to have_attributes(status: 200, body: 'arrays work')

        get '/', splines: '{"x":4,"ints":[2]}'
        expect(last_response).to have_attributes(status: 400, body: 'splines[x] does not have a valid value')

        get '/', splines: '[{"x":1,"ints":[]},{"x":4,"ints":[]}]'
        expect(last_response).to have_attributes(status: 400, body: 'splines[x] does not have a valid value')
      end

      it 'parses a payload containing a blank line' do
        subject.params do
          requires :splines, type: JSON do
            requires :x, type: Integer
          end
        end
        subject.get '/' do
          params[:splines][:x]
        end

        get '/', splines: <<~JSON
          {"x": 1,

          "ints": [1, 2]}
        JSON
        expect(last_response).to have_attributes(status: 200, body: '1')
      end

      it 'accepts Array[JSON] shorthand' do
        subject.params do
          requires :splines, type: Array[JSON] do
            requires :x, type: Integer, values: [1, 2, 3]
            requires :y
          end
        end
        subject.get '/' do
          params[:splines].first[:y].class.to_s
          spline = params[:splines].first
          "#{spline[:x].class}.#{spline[:y].class}"
        end

        get '/', splines: '{"x":"1","y":"woof"}'
        expect(last_response).to have_attributes(status: 200, body: "#{integer_class_name}.String")

        get '/', splines: '[{"x":1,"y":2},{"x":1,"y":"quack"}]'
        expect(last_response).to have_attributes(status: 200, body: "#{integer_class_name}.#{integer_class_name}")

        # A bare object is coerced into a one-element array, so it reports
        # against that element the same way an explicit array does.
        get '/', splines: '{"x":"4","y":"woof"}'
        expect(last_response).to have_attributes(status: 400, body: 'splines[0][x] does not have a valid value')

        get '/', splines: '[{"x":"4","y":"woof"}]'
        expect(last_response).to have_attributes(status: 400, body: 'splines[0][x] does not have a valid value')
      end

      it 'reports Array[JSON] errors against the element that failed' do
        subject.params do
          requires :splines, type: Array[JSON] do
            requires :x, type: Integer
          end
        end
        subject.get('/') { 'ok' }

        get '/', splines: '[{"x":1},{},{"x":3}]'
        expect(last_response).to have_attributes(status: 400, body: 'splines[1][x] is missing')
      end

      it 'reports every failing Array[JSON] element, not just one' do
        subject.params do
          requires :splines, type: Array[JSON] do
            requires :x, type: Integer
          end
        end
        subject.get('/') { 'ok' }

        get '/', splines: '[{},{}]'
        expect(last_response).to have_attributes(status: 400, body: 'splines[0][x] is missing, splines[1][x] is missing')
      end

      it "doesn't make sense using coerce_with" do
        expect do
          subject.params do
            requires :bad, type: JSON, coerce_with: JSON do
              requires :x
            end
          end
        end.to raise_error(ArgumentError)

        expect do
          subject.params do
            requires :bad, type: Array[JSON], coerce_with: JSON do
              requires :x
            end
          end
        end.to raise_error(ArgumentError)
      end
    end

    context 'multiple types' do
      it 'coerces to first possible type' do
        subject.params do
          requires :a, types: [Grape::API::Boolean, Integer, String]
        end
        subject.get '/' do
          params[:a].class.to_s
        end

        get '/', a: 'true'
        expect(last_response).to have_attributes(status: 200, body: 'TrueClass')

        get '/', a: '5'
        expect(last_response).to have_attributes(status: 200, body: eq(integer_class_name))

        get '/', a: 'anything else'
        expect(last_response).to have_attributes(status: 200, body: 'String')
      end

      it 'falls back to a custom type for scalars and preserves an Enumerator from coerce_with' do
        custom_type = Class.new do
          def self.parse(value) = "#{value}haha"
          def self.parsed?(value) = value.is_a?(String)
        end
        subject.params do
          optional :a, types: [Array[custom_type], custom_type]
        end
        subject.get('/fallback') { params[:a].to_json }

        stub_const('Color', Class.new do
          def self.parse(value) = value
          def self.parsed?(value) = %w[red blue].include?(value)
        end)
        subject.params do
          optional :a, types: [Array[Color], Integer], coerce_with: ->(v) { v.split(',').each }
        end
        subject.get('/') { params[:a].to_json }

        get '/fallback', a: '1'
        expect(last_response).to have_attributes(status: 200, body: '"1haha"')

        get '/fallback', a: %w[1 2]
        expect(last_response).to have_attributes(status: 200, body: '["1haha","2haha"]')

        get '/?a=red,blue'
        expect(last_response).to have_attributes(status: 200, body: '["red","blue"]')
      end

      it 'fails when no coercion is possible' do
        subject.params do
          requires :a, types: [Grape::API::Boolean, Integer]
        end
        subject.get '/' do
          params[:a].class.to_s
        end

        get '/', a: true
        expect(last_response).to have_attributes(status: 200, body: 'TrueClass')

        get '/', a: 'not good'
        expect(last_response).to have_attributes(status: 400, body: 'a is invalid')
      end

      it 'tries the next type when a custom type raises' do
        uri_type = Class.new do
          def self.parse(value) = URI.parse(value)
          def self.parsed?(value) = value.is_a?(URI::HTTPS)
        end
        subject.params do
          requires :a, types: [uri_type, Array[uri_type]]
        end
        subject.get('/') { params[:a].map(&:host).join(',') }

        get '/', a: %w[https://a.example https://b.example]
        expect(last_response).to have_attributes(status: 200, body: 'a.example,b.example')
      end

      it 'keeps the message of a custom type that rejects the value' do
        color = Class.new do
          def self.parse(value)
            return value if %w[red blue].include?(value)

            Grape::Validations::Types::InvalidValue.new('is not a color')
          end

          def self.parsed?(value) = %w[red blue].include?(value)
        end
        subject.params do
          optional :a, types: [color, Array[color]]
          optional :b, types: [color, Integer]
        end
        subject.get('/') { 'ok' }

        get '/', a: 'green'
        expect(last_response).to have_attributes(status: 400, body: 'a is not a color')

        get '/', b: 'green'
        expect(last_response).to have_attributes(status: 400, body: 'b is not a color')
      end

      it 'uses the message given with the types over the one a custom type rejects with' do
        color = Class.new do
          def self.parse(value)
            return value if %w[red blue].include?(value)

            Grape::Validations::Types::InvalidValue.new('is not a color')
          end

          def self.parsed?(value) = %w[red blue].include?(value)
        end
        subject.params do
          optional :a, types: { value: [color, Integer], message: 'is not a color or a number' }
        end
        subject.get('/') { 'ok' }

        get '/', a: 'green'
        expect(last_response).to have_attributes(status: 400, body: 'a is not a color or a number')
      end

      context 'for primitive collections' do
        before do
          subject.params do
            optional :a, types: [String, Array[String]]
            optional :b, types: [Array[Integer], Array[String]]
            optional :c, type: Array[Integer, String]
            optional :d, types: [Integer, String, Set[Integer, String]]
          end
          subject.get '/' do
            (
              params[:a] ||
              params[:b] ||
              params[:c] ||
              params[:d]
            ).inspect
          end
        end

        it 'allows singular form declaration' do
          get '/', a: 'one way'
          expect(last_response).to have_attributes(status: 200, body: '"one way"')

          get '/', a: %w[the other]
          expect(last_response).to have_attributes(status: 200, body: '["the", "other"]')

          get '/', a: { a: 1, b: 2 }
          expect(last_response).to have_attributes(status: 400, body: 'a is invalid')

          get '/', a: [1, 2, 3]
          expect(last_response).to have_attributes(status: 200, body: '["1", "2", "3"]')
        end

        it 'allows multiple collection types' do
          get '/', b: [1, 2, 3]
          expect(last_response).to have_attributes(status: 200, body: '[1, 2, 3]')

          get '/', b: %w[1 2 3]
          expect(last_response).to have_attributes(status: 200, body: '[1, 2, 3]')

          get '/', b: [1, true, 'three']
          expect(last_response).to have_attributes(status: 200, body: '["1", "true", "three"]')
        end

        it 'allows collections with multiple types' do
          get '/', c: [1, '2', true, 'three']
          expect(last_response).to have_attributes(status: 200, body: '[1, 2, "true", "three"]')

          get '/', d: '1'
          expect(last_response).to have_attributes(status: 200, body: '1')

          get '/', d: 'one'
          expect(last_response).to have_attributes(status: 200, body: '"one"')

          get '/', d: %w[1 two]
          expect(last_response).to have_attributes(status: 200, body: [1, 'two'].to_set.to_s)
        end

        it 'rejects a collection with multiple types given something other than a collection' do
          get '/', c: 'three'
          expect(last_response).to have_attributes(status: 400, body: 'c is invalid')
        end

        it 'rejects a collection with multiple types holding a member of none of them' do
          get '/', c: [1, { two: 2 }]
          expect(last_response).to have_attributes(status: 400, body: 'c is invalid')

          get '/', d: [{ one: 1 }]
          expect(last_response).to have_attributes(status: 400, body: 'd is invalid')
        end
      end

      context 'custom coercion rules' do
        before do
          subject.params do
            requires :a, types: [Grape::API::Boolean, String], coerce_with: (lambda do |val|
              case val
              when 'yup'
                true
              when 'false'
                0
              else
                val
              end
            end)
          end
          subject.get '/' do
            params[:a].class.to_s
          end
        end

        it 'respects :coerce_with' do
          get '/', a: 'yup'
          expect(last_response).to have_attributes(status: 200, body: 'TrueClass')
        end

        it 'still validates type' do
          get '/', a: 'false'
          expect(last_response).to have_attributes(status: 400, body: 'a is invalid')
        end

        it 'performs no additional coercion' do
          get '/', a: 'true'
          expect(last_response).to have_attributes(status: 200, body: 'String')
        end
      end

      context 'custom coercion rules given as an object with a parse method' do
        let(:parser) do
          Module.new do
            def self.parse(val)
              val == 'yup' ? true : val
            end
          end
        end

        before do
          parser = self.parser
          subject.params do
            requires :a, types: [Grape::API::Boolean, Integer], coerce_with: parser
          end
          subject.get '/' do
            params[:a].inspect
          end
        end

        it 'coerces with its parse method' do
          get '/', a: 'yup'
          expect(last_response).to have_attributes(status: 200, body: 'true')
        end

        it 'still validates type' do
          get '/', a: 'nope'
          expect(last_response).to have_attributes(status: 400, body: 'a is invalid')
        end
      end

      context 'a variant-member-type collection given coerce_with as an object with a parse method' do
        let(:parser) do
          Module.new do
            def self.parse(val)
              val.split(',').map { |member| member.match?(/\A\d+\z/) ? member.to_i : member }
            end
          end
        end

        before do
          parser = self.parser
          subject.params do
            requires :a, type: [Integer, String], coerce_with: parser
          end
          subject.get '/' do
            params[:a].inspect
          end
        end

        it 'coerces with its parse method' do
          get '/', a: '1,two,3'
          expect(last_response).to have_attributes(status: 200, body: '[1, "two", 3]')
        end
      end

      # The custom method's result is only type-checked, for an Array member
      # type as for any other: neither the collection nor its elements are
      # coerced any further.
      context 'custom coercion rules with an Array member type' do
        before do
          subject.params do
            requires :a, types: [[Integer], String], coerce_with: (lambda do |val|
              case val
              when 'integers' then [1, 2]
              when 'strings' then %w[1 2]
              when 'blank' then ''
              else val
              end
            end)
          end
          subject.get '/' do
            params[:a].inspect
          end
        end

        it 'accepts an Array of the member type' do
          get '/', a: 'integers'
          expect(last_response.body).to eq('[1, 2]')
        end

        it 'does not coerce the elements' do
          get '/', a: 'strings'
          expect(last_response).to have_attributes(status: 400, body: 'a is invalid')
        end

        it 'does not coerce a blank String into an Array' do
          get '/', a: 'blank'
          expect(last_response.body).to eq('""')
        end
      end

      it 'may not be supplied together with a single type' do
        expect do
          subject.params do
            requires :a, type: Integer, types: [Integer, String]
          end
        end.to raise_exception ArgumentError
      end
    end

    context 'converter' do
      it 'does not build a coercer multiple times' do
        subject.params do
          requires :something, type: Array[String]
        end
        subject.get

        expect(Grape::Validations::Types::ArrayCoercer).to(
          receive(:new).at_most(:once).and_call_original
        )

        10.times { get '/' }
      end
    end
  end
end
