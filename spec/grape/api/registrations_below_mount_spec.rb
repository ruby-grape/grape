# frozen_string_literal: true

describe Grape::API do
  context 'when a namespace declares something below an API mounted in it' do
    let(:mounted_api) do
      Class.new(described_class) do
        get(:stats) { 'stats' }
        get(:raise) { raise ArgumentError }
      end
    end

    def warning_for(routes, declared)
      "Grape: since 4.2.0, #{routes} also goes through what is declared below its mount in the same scope: #{declared} " \
        "(see UPGRADING.md). Declare those above the mount, or in a namespace holding only the routes they should cover.\n"
    end

    describe 'http_basic' do
      let(:app) do
        api = mounted_api
        Class.new(described_class) do
          namespace(:admin) do
            mount api
            http_basic { |username, _password| username == 'allow' }
          end
        end
      end

      it 'protects the mounted routes' do
        expect { get '/admin/stats' }.to output(warning_for('GET /admin/stats, GET /admin/raise', '`auth :http_basic`')).to_stderr
        expect(last_response).to be_unauthorized
        get '/admin/stats', {}, 'HTTP_AUTHORIZATION' => encode_basic_auth('allow', 'whatever')
        expect(last_response.body).to eq('stats')
      end
    end

    describe 'a callback' do
      let(:app) do
        inner = Class.new(described_class).tap { |api| api.mount mounted_api }
        Class.new(described_class) do
          namespace(:admin) do
            mount inner
            before { error!('Unauthorized', 401) }
          end
        end
      end

      it 'runs for the routes of an API mounted in the mounted one' do
        expect { get '/admin/stats' }.to output(warning_for('GET /admin/stats, GET /admin/raise', '`before`')).to_stderr
        expect(last_response).to be_unauthorized
      end
    end

    describe 'rescue_from' do
      let(:app) do
        api = mounted_api
        Class.new(described_class) do
          namespace(:admin) do
            mount api
            rescue_from(ArgumentError) { error!('rescued', 418) }
          end
        end
      end

      it 'rescues what the mounted routes raise' do
        expect { get '/admin/raise' }.to output(warning_for('GET /admin/stats, GET /admin/raise', '`rescue_from`')).to_stderr
        expect(last_response.status).to eq(418)
      end
    end

    describe 'a setting' do
      let(:app) do
        api = mounted_api
        Class.new(described_class) do
          namespace(:admin) do
            mount api
            version 'v2', using: :path
          end
        end
      end

      it 'leaves the mounted routes as they were, without a warning' do
        expect { get '/admin/stats' }.not_to output.to_stderr
        expect(last_response.body).to eq('stats')
      end
    end
  end
end
