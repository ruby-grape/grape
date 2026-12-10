# frozen_string_literal: true

# How a validator Grape does not ship is built and called, whichever of the
# signatures before and after 5.0 it has.
describe Grape::Validations::CustomValidator do
  subject(:app) { Class.new(Grape::API) }

  def post_json(path, body, headers = {})
    post path, body.to_json, headers.merge('CONTENT_TYPE' => 'application/json')
  end

  before do
    stub_const('ShortValidator', validator_class)
    Grape::Validations.register(ShortValidator)
    app.params do
      requires :user, type: Hash do
        optional :name, short: 3
      end
    end
    app.post('/') { 'ok' }
  end

  after { Grape::Validations.deregister(:short) }

  context 'when its initialize takes no scope' do
    let(:validator_class) do
      Class.new(Grape::Validations::Validators::Base) do
        def initialize(attrs, options, required, opts)
          super
          @limit = options
        end

        def validate_param!(attr_name, params)
          return if params[attr_name].length <= @limit

          validation_error!(attr_name, "is longer than #{@limit}")
        end
      end
    end

    it 'names the param in its scope' do
      post_json '/', user: { name: 'abcd' }
      expect(last_response.body).to eq('user[name] is longer than 3')
    end
  end

  context 'when its validate takes the scope' do
    let(:validator_class) do
      Class.new(Grape::Validations::Validators::Base) do
        def validate(request, scope)
          params = scope.params(request.params)
          return unless params.is_a?(Hash) && params[@attrs.first].to_s.length > @options

          validation_error!(@attrs.first, 'is too long')
        end
      end
    end

    it 'runs it in the scope that declared it' do
      post_json '/', user: { name: 'abcd' }
      expect(last_response.body).to eq('user[name] is too long')
    end
  end

  context 'when its validate takes no scope' do
    let(:validator_class) do
      Class.new(Grape::Validations::Validators::Base) do
        def validate(request)
          params = @scope.params(request.params)
          return unless params.is_a?(Hash) && params[@attrs.first].to_s.length > @options

          validation_error!(@attrs.first, 'is too long')
        end
      end
    end

    it 'runs it in the scope it was built with' do
      post_json '/', user: { name: 'abcd' }
      expect(last_response.body).to eq('user[name] is too long')
    end
  end
end
