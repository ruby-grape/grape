# frozen_string_literal: true

describe Grape::API do
  context 'when mounting a subclass of an API' do
    let(:trail) do
      Class.new(Grape::Middleware::Base) do
        def before = (env['spec.trail'] ||= []) << 'middleware'
      end
    end

    let(:base_api) do
      trail = self.trail
      Class.new(described_class) do
        prefix 'v2'
        format :json
        use trail
        helpers do
          def current_user = 'alice'
        end
        before do
          error!('Unauthorized', 401) unless headers['X-Token'] == 'secret'
          env['spec.trail'] << 'base'
        end

        rescue_from(ArgumentError) { error!('rescued by the superclass', 418) }
      end
    end

    let(:sub_api) do
      Class.new(base_api) do
        get(:user) { { user: current_user } }
        get(:trail) { env['spec.trail'] }
        get(:raise) { raise ArgumentError }
      end
    end

    def app
      api = sub_api
      Class.new(described_class) { mount api }
    end

    it 'keeps the helpers its superclass declares' do
      get '/v2/user', {}, 'HTTP_X_TOKEN' => 'secret'
      expect(last_response.status).to eq(200)
      expect(last_response.body).to eq({ user: 'alice' }.to_json)
    end

    it 'runs the before filters its superclass declares' do
      get '/v2/user'
      expect(last_response.status).to eq(401)
    end

    it 'goes through the middleware its superclass declares' do
      get '/v2/trail', {}, 'HTTP_X_TOKEN' => 'secret'
      expect(last_response.body).to eq(%w[middleware base].to_json)
    end

    it 'rescues with the handlers its superclass declares' do
      get '/v2/raise', {}, 'HTTP_X_TOKEN' => 'secret'
      expect(last_response.status).to eq(418)
      expect(last_response.body).to eq({ error: 'rescued by the superclass' }.to_json)
    end

    it 'takes the prefix its superclass declares, as it would its own' do
      own_prefix = Class.new(described_class) do
        prefix 'v2'
        get(:own) { 'own' }
      end
      api = sub_api
      mounting = Class.new(described_class) do
        mount api => '/x'
        mount own_prefix => '/x'
      end

      expect(mounting.routes.map(&:path)).to include('/x/v2/user(.json)', '/x/v2/own(.:format)')
    end

    it 'keeps what each of its superclasses declares' do
      middle = Class.new(base_api) do
        helpers do
          def role = 'admin'
        end
      end
      leaf = Class.new(middle) do
        get(:whoami) { { user: current_user, role: } }
      end
      mounting = Class.new(described_class) { mount leaf }

      response = Rack::MockRequest.new(mounting).get('/v2/whoami', 'HTTP_X_TOKEN' => 'secret')
      expect(response.body).to eq({ user: 'alice', role: 'admin' }.to_json)
    end

    context 'when the API mounting it inherits from the same superclass' do
      def app
        api = sub_api
        Class.new(base_api) do
          before { env['spec.trail'] << 'root' }

          mount api
        end
      end

      it 'applies what the superclass declares once' do
        get '/v2/trail', {}, 'HTTP_X_TOKEN' => 'secret'
        expect(last_response.body).to eq(%w[middleware base root].to_json)
      end
    end

    context 'when its superclass mounts it' do
      let(:mounting) do
        api = base_api
        Class.new(described_class) { mount api }
      end

      before { base_api.mount sub_api }

      def app
        mounting
      end

      it 'applies what the superclass declares once' do
        get '/v2/trail', {}, 'HTTP_X_TOKEN' => 'secret'
        expect(last_response).to have_attributes(status: 200, body: %w[middleware base].to_json)
      end

      it 'still runs the before filters its superclass declares' do
        get '/v2/trail'
        expect(last_response.status).to eq(401)
      end

      it 'applies what the superclass declares after the mounts once' do
        mounting
        base_api.before { env['spec.trail'] << 'late' }

        get '/v2/trail', {}, 'HTTP_X_TOKEN' => 'secret'
        expect(last_response).to have_attributes(status: 200, body: %w[middleware base late].to_json)
      end

      it 'applies what the superclass declares once when the superclass is configured and served directly' do
        base_api.configure { |config| config[:realm] = 'Base' }

        response = Rack::MockRequest.new(base_api).get('/v2/trail', 'HTTP_X_TOKEN' => 'secret')
        expect(response.body).to eq(%w[middleware base].to_json)
      end
    end

    context 'when it inherits from a subclass of the superclass the mounting API inherits from' do
      def app
        authed = Class.new(base_api) { before { env['spec.trail'] << 'authed' } }
        api = Class.new(authed) { get(:trail) { env['spec.trail'] } }
        Class.new(base_api) { mount api }
      end

      it 'applies what the superclass declares once and what the subclass declares too' do
        get '/v2/trail', {}, 'HTTP_X_TOKEN' => 'secret'
        expect(last_response.body).to eq(%w[middleware base authed].to_json)
      end
    end

    context 'when the API in between does not inherit from the superclass, but the one mounting it does' do
      def app
        api = sub_api
        between = Class.new(described_class) { mount api }
        Class.new(base_api) { mount between }
      end

      it 'applies what the superclass declares once' do
        get '/v2/trail', {}, 'HTTP_X_TOKEN' => 'secret'
        expect(last_response.body).to eq(%w[middleware base].to_json)
      end
    end

    context 'when the superclass declares something after the mount' do
      let(:base_api) { Class.new(described_class) }
      let(:sub_api) { Class.new(base_api) { get(:trail) { Array(env['spec.trail']).join(' ') } } }
      let!(:mounting) do
        api = sub_api
        Class.new(described_class) { mount api }
      end

      def app
        mounting
      end

      it 'goes through the authentication declared then' do
        base_api.http_basic { |username, password| username == 'alice' && password == 'secret' }

        get '/trail'
        expect(last_response.status).to eq(401)
        basic_authorize 'alice', 'secret'
        get '/trail'
        expect(last_response.status).to eq(200)
      end

      it 'takes the prefix declared then' do
        base_api.prefix 'v2'

        get '/v2/trail'
        expect(last_response.status).to eq(200)
      end

      it 'reaches a mounted subclass of its subclass' do
        top = Class.new(described_class)
        leaf = Class.new(Class.new(top)) { get(:leaf) { Array(env['spec.trail']).join(' ') } }
        mounting = Class.new(described_class) { mount leaf }
        top.before { (env['spec.trail'] ||= []) << 'top' }

        expect(Rack::MockRequest.new(mounting).get('/leaf').body).to eq('top')
      end

      it 'applies what each superclass declares then once when the mounting API inherits from one too' do
        middle = Class.new(base_api)
        leaf = Class.new(middle) { get(:leaf) { env['spec.trail'].join(' ') } }
        mounting = Class.new(base_api) { mount leaf }
        base_api.before { (env['spec.trail'] ||= []) << 'base' }
        middle.before { env['spec.trail'] << 'middle' }

        expect(Rack::MockRequest.new(mounting).get('/leaf').body).to eq('base middle')
      end

      context 'when it waits for the configuration of the mount' do
        let(:credentials) { proc { |username, password| username == 'alice' && password == 'secret' } }

        it 'goes through the authentication a mounted block declares then' do
          check = credentials
          base_api.mounted { http_basic(&check) }

          get '/trail'
          expect(last_response.status).to eq(401)
          basic_authorize 'alice', 'secret'
          get '/trail'
          expect(last_response.status).to eq(200)
        end

        it 'asks for credentials in the realm the mount configures' do
          api = Class.new(base_api) { get(:secret) { 'secret' } }
          mounting = Class.new(described_class) { mount api, with: { realm: 'Mounted' } }
          base_api.http_basic(realm: base_api.configuration[:realm], &credentials)

          response = Rack::MockRequest.new(mounting).get('/secret')
          expect(response.status).to eq(401)
          expect(response.headers['www-authenticate']).to eq('Basic realm="Mounted"')
        end

        it 'reaches a mount in a namespace' do
          api = sub_api
          mounting = Class.new(described_class) { namespace(:admin) { mount api } }
          check = credentials
          base_api.mounted { http_basic(&check) }

          expect(Rack::MockRequest.new(mounting).get('/admin/trail').status).to eq(401)
        end

        it 'reaches a mounted subclass of its subclass' do
          leaf = Class.new(Class.new(base_api)) { get(:leaf) { 'leaf' } }
          mounting = Class.new(described_class) { mount leaf }
          check = credentials
          base_api.mounted { http_basic(&check) }

          expect(Rack::MockRequest.new(mounting).get('/leaf').status).to eq(401)
        end

        it 'runs the filters a mounted block declares then ahead of those of the subclass, without a warning' do
          leaf = Class.new(base_api) do
            before { env['spec.trail'] << 'leaf' }

            get(:leaf) { env['spec.trail'].join(' ') }
          end
          mounting = Class.new(described_class) { mount leaf }
          base_api.mounted { before { (env['spec.trail'] ||= []) << 'base' } }

          response = nil
          expect { response = Rack::MockRequest.new(mounting).get('/leaf') }.not_to output.to_stderr
          expect(response.body).to eq('base leaf')
        end

        it 'runs a mounted block declared then once when an API the subclass is mounted in inherits from it too' do
          leaf = Class.new(base_api) { get(:leaf) { env['spec.trail'].join(' ') } }
          middle = Class.new(base_api) { mount leaf }
          mounting = Class.new(described_class) { mount middle }
          base_api.mounted { before { (env['spec.trail'] ||= []) << 'base' } }

          expect(Rack::MockRequest.new(mounting).get('/leaf').body).to eq('base')
        end

        it 'runs a mounted block declared then once where the subclass is mounted or served afterwards' do
          base_api.mounted { before { (env['spec.trail'] ||= []) << 'base' } }
          api = sub_api
          later = Class.new(described_class) { mount api }

          expect(Rack::MockRequest.new(later).get('/trail').body).to eq('base')
          expect(Rack::MockRequest.new(sub_api).get('/trail').body).to eq('base')
        end

        it 'does not take the routes a mounted block declares then' do
          base_api.mounted { get(:internal) { 'internal' } }

          get '/internal'
          expect(last_response.status).to eq(404)
        end

        it 'serves a route the subclass declares afterwards on the path of one a mounted block declared then' do
          base_api.mounted { get(:shadowed) { 'superclass' } }
          sub_api.get(:shadowed) { 'subclass' }

          get '/shadowed'
          expect(last_response.body).to eq('subclass')
        end

        it 'does not hold a route the subclass declares afterwards to the params a mounted block declared then' do
          base_api.mounted { params { requires :token } }
          sub_api.get(:later) { 'later' }

          get '/later'
          expect(last_response.status).to eq(200)
        end
      end
    end
  end

  context 'when a module is prepended to an instance class' do
    let(:prepended) { Module.new }
    let(:base_api) { Class.new(described_class).tap { |api| api.base_instance.prepend(prepended) } }
    let(:shared_api) { Class.new(base_api) { format :json } }
    let(:sub_api) { Class.new(shared_api) { get(:ping) { { ping: 'pong' } } } }

    context 'above the superclass of the mounted API' do
      def app
        api = sub_api
        Class.new(base_api) { mount api }
      end

      it 'mounts the API with what its superclass declares' do
        get '/ping'
        expect(last_response.status).to eq(200)
        expect(last_response.body).to eq({ ping: 'pong' }.to_json)
      end
    end

    context 'on the superclass of the mounted API' do
      let(:shared_api) { Class.new(base_api) { format :json }.tap { |api| api.base_instance.prepend(prepended) } }

      def app
        api = sub_api
        Class.new(shared_api) { mount api }
      end

      it 'mounts the API' do
        get '/ping'
        expect(last_response.status).to eq(200)
        expect(last_response.body).to eq({ ping: 'pong' }.to_json)
      end
    end
  end
end
