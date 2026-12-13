# frozen_string_literal: true

describe Grape::Endpoint do
  subject { Class.new(Grape::API) }

  let(:app) { subject }

  # A route block, a filter and a helper run on the endpoint, so the instance
  # variables they set are the endpoint's own (#2139). +@env+ and +@request+
  # keep their names until 5.0.
  %i[@stream @body @status @header @state].each do |ivar|
    context "when a route sets #{ivar}" do
      before do
        record = Struct.new(:name).new('record') # a model, like the Stream of #2139
        subject.format :json
        subject.rescue_from(ArgumentError) { error!('rescued', 418) }
        subject.params { optional :a }
        subject.post(:things) do
          instance_variable_set(ivar, record)
          header 'x-a', '1'
          { path: env['PATH_INFO'], a: declared(params)[:a], ip: request.ip }
        end
        subject.get(:raise) do
          instance_variable_set(ivar, record)
          raise ArgumentError
        end
      end

      it 'answers as the route would without it' do
        post '/things', a: '1'
        expect(last_response.status).to eq(201)
        expect(last_response.headers['x-a']).to eq('1')
        expect(JSON.parse(last_response.body)).to eq('path' => '/things', 'a' => '1', 'ip' => '127.0.0.1')
      end

      it 'answers an exception through its rescue_from' do
        get '/raise'
        expect(last_response.status).to eq(418)
      end
    end
  end

  it 'keeps what it holds of a request in instance variables named with a leading underscore' do
    held = []
    subject.format :json
    subject.params { optional :a }
    subject.finally { held.concat(instance_variables) }
    subject.get do
      header 'x-a', '1'
      cookies[:a] = 'b'
      declared(params)
    end

    get '/', a: '1'
    expect(held).not_to be_empty
    expect(held.grep_v(/\A@_/)).to contain_exactly(:@env, :@request)
  end

  # Until 5.0, when they become +@_env+ and +@_request+.
  context 'when a helper reads @env and @request' do
    subject do
      Class.new(Grape::API) do
        format :json
        helpers do
          def from_ivars
            { path: @env['PATH_INFO'], ip: @request.ip }
          end
        end
        get(:things) { from_ivars }
      end
    end

    it 'still finds the env and the request there' do
      get '/things'
      expect(JSON.parse(last_response.body)).to eq('path' => '/things', 'ip' => '127.0.0.1')
    end
  end
end
