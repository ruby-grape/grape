# frozen_string_literal: true

# How a validator Grape does not ship is built and called, whichever of the
# signatures before and after 5.0 it has, and what is deprecated until then.
describe Grape::Validations::CustomValidator do
  subject(:app) { Class.new(Grape::API) }

  def declare
    app.params do
      optional :user, type: Hash do
        optional :name, short: 3
      end
    end
    app.post('/') { 'ok' }
  end

  def declare_oneof
    app.params do
      requires :user, type: Hash, oneof: [proc { requires :name, short: 3 }, proc { requires :id, type: Integer }]
    end
    app.post('/') { 'ok' }
  end

  def post_name(name)
    post '/', { user: { name: } }.to_json, 'CONTENT_TYPE' => 'application/json'
  end

  before do
    stub_const('ShortValidator', validator_class)
    Grape::Validations.register(ShortValidator)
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

    before { declare }

    it 'names the param in its scope' do
      post_name 'abcd'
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

    before { declare }

    it 'runs it in the scope that declared it' do
      post_name 'abcd'
      expect(last_response.body).to eq('user[name] is too long')
    end
  end

  context 'when a oneof variant declares it' do
    let(:validator_class) do
      Class.new(Grape::Validations::Validators::Base) do
        def validate_param!(attr_name, params)
          validation_error!(attr_name, 'is too long') if params[attr_name].length > @options
        end
      end
    end

    before { declare_oneof }

    it 'picks the variant it accepts' do
      post_name 'abc'
      expect(last_response.status).to eq(201)
    end

    it 'rejects a value no variant accepts' do
      post_name 'abcd'
      expect(last_response.body).to eq('user does not match any of the allowed schemas')
    end
  end

  context 'when it reads @scope' do
    let(:validator_class) do
      Class.new(Grape::Validations::Validators::Base) do
        def validate_param!(attr_name, params)
          return if params[attr_name].length <= @options

          raise Grape::Exceptions::Validation.new(params: [@scope.full_name(attr_name)], message: 'is too long')
        end
      end
    end

    before { declare }

    it 'is deprecated when it does' do
      expect { post_name 'abcd' }.to raise_error(ActiveSupport::DeprecationException, /`@scope` and `scope` in `ShortValidator` are deprecated/)
    end

    it 'says so once' do
      expect(Grape.deprecator).to receive(:warn).once
      2.times { post_name 'abcd' }
    end

    it 'still finds the scope there' do
      Grape.deprecator.silence { post_name 'abcd' }
      expect(last_response.body).to eq('user[name] is too long')
    end

    it 'is not deprecated while it does not' do
      post_name 'abc'
      expect(last_response.status).to eq(201)
    end
  end

  context 'when its initialize takes the scope' do
    let(:validator_class) do
      Class.new(Grape::Validations::Validators::Base) do
        def initialize(attrs, options, required, scope, opts)
          super
          @limit = options
        end

        def validate_param!(attr_name, params)
          return if params[attr_name].length <= @limit

          validation_error!(attr_name, "is longer than #{@limit}")
        end
      end
    end

    it 'is deprecated when declared' do
      expect { declare }.to raise_error(ActiveSupport::DeprecationException, /`ShortValidator#initialize` taking the scope of its params is deprecated/)
    end

    it 'still builds it' do
      Grape.deprecator.silence { declare }
      post_name 'abcd'
      expect(last_response.body).to eq('user[name] is longer than 3')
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

    it 'is deprecated when declared' do
      expect { declare }.to raise_error(ActiveSupport::DeprecationException, /`ShortValidator#validate\(request\)` without a scope argument is deprecated/)
    end

    it 'runs it in the scope it was built with' do
      Grape.deprecator.silence { declare }
      post_name 'abcd'
      expect(last_response.body).to eq('user[name] is too long')
    end
  end

  context 'when its validate! takes no scope' do
    let(:validator_class) do
      Class.new(Grape::Validations::Validators::Base) do
        def validate!(params)
          scoped = @scope.params(params)
          return unless scoped.is_a?(Hash) && scoped[@attrs.first].to_s.length > @options

          validation_error!(@attrs.first, 'is too long')
        end
      end
    end

    it 'is deprecated when declared' do
      expect { declare }.to raise_error(ActiveSupport::DeprecationException, /`ShortValidator#validate!\(params\)` without a scope argument is deprecated/)
    end

    it 'runs it in the scope it was built with' do
      Grape.deprecator.silence { declare }
      post_name 'abcd'
      expect(last_response.body).to eq('user[name] is too long')
    end

    it 'leaves an optional scope that was left out alone' do
      Grape.deprecator.silence { declare }
      post '/', '{}', 'CONTENT_TYPE' => 'application/json'
      expect(last_response.status).to eq(201)
    end

    it 'tells a oneof variant apart with it' do
      Grape.deprecator.silence { declare_oneof }
      post_name 'abc'
      expect(last_response.status).to eq(201)
    end
  end
end
