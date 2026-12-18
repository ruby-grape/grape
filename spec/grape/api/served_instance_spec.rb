# frozen_string_literal: true

describe Grape::API do
  def status_of(api, path)
    Rack::MockRequest.new(api).get(path).status
  end

  def finished(threads)
    threads.map { |thread| thread.join(5) ? thread.value : :stuck }
  ensure
    threads.each(&:kill)
  end

  def middleware(&on_initialize)
    Class.new(Grape::Middleware::Base) do
      define_method(:initialize) do |*args, **options|
        super(*args, **options)
        instance_exec(&on_initialize)
      end
    end
  end

  # Compiles a new API whose middleware, on the next compilation only,
  # signals +compiling+ and then lists the routes of +listed+.
  def recompiling_api(listed, compiling:)
    armed = false
    api = Class.new(described_class)
    api.use(middleware do
      next unless armed

      armed = false
      compiling << true
      Thread.pass
      listed.routes
    end)
    api.get(:y) { 'y' }
    api.compile!
    api.change!
    armed = true
    api
  end

  uses = {
    routes: proc(&:routes),
    compile!: proc(&:compile!),
    recognize_path: proc { |api| api.recognize_path('/x') },
    new: proc(&:new),
    call: proc { |api| Rack::MockRequest.new(api).get('/x') }
  }

  uses.each do |method, use|
    it "serves an API whose mounted block uses #{method} on another API" do
      other = Class.new(described_class) { mounted { get(:x) { 'other' } } }
      api = Class.new(described_class) do
        mounted do
          use.call(other)
          http_basic { |_user, _password| false }
        end
        get(:x) { 'open' }
      end

      expect(status_of(api, '/x')).to eq 401
    end
  end

  uses.except(:routes).each do |method, use|
    it "raises RuntimeError on every request when a mounted block uses #{method} on its own API" do
      api = Class.new(described_class)
      api.mounted { use.call(api) }
      api.get(:x) { 'open' }

      2.times { expect { status_of(api, '/x') }.to raise_error(RuntimeError, /is being built/) }
    end
  end

  it 'answers the base routes to a mounted block that lists its own API, and serves the API' do
    api = Class.new(described_class)
    listed = nil
    api.mounted do
      listed = api.routes.map(&:path)
      http_basic { |_user, _password| false }
    end
    api.get(:x) { 'open' }

    expect(status_of(api, '/x')).to eq 401
    expect(listed).to eq ['/x(.:format)']
  end

  uses.slice(:compile!, :call).each do |method, use|
    it "raises RuntimeError when a middleware's initialize uses #{method} on the API it is used in" do
      api = Class.new(described_class)
      api.use(middleware { use.call(api) })
      api.get(:x) { 'x' }

      2.times { expect { status_of(api, '/x') }.to raise_error(RuntimeError, /is being compiled/) }
    end
  end

  it 'does not deadlock a build that compiles an API with a compilation that lists one' do
    building = Queue.new
    compiling = Queue.new
    other = Class.new(described_class) { mounted { get(:other) { 'other' } } }
    listed = Class.new(described_class) { mounted { get(:listed) { 'listed' } } }
    built = Class.new(described_class) do
      mounted do
        building << true
        compiling.pop(timeout: 0.05)
        other.compile!
      end
      get(:x) { 'x' }
    end
    compiled = recompiling_api(listed, compiling:)

    expect(finished([Thread.new { status_of(built, '/x') }, Thread.new { building.pop && compiled.compile! && :compiled }])).to eq [200, :compiled]
  end

  it 'builds one instance for racing first requests' do
    other = Class.new(described_class) { mounted { get(:other) { 'other' } } }
    builds = 0
    api = Class.new(described_class) do
      mounted do
        builds += 1
        other.routes
        Thread.pass
        http_basic { |_user, _password| false }
      end
      get(:x) { 'open' }
    end

    expect(finished(Array.new(8) { Thread.new { status_of(api, '/x') } })).to all(eq(401))
    expect(builds).to eq 1
  end

  context 'with a mounted block that needs a configuration' do
    let!(:api) do
      Class.new(described_class) do
        get(:static) { 'static' }
        mounted { get(configuration[:path].to_sym) { 'configured' } }
      end
    end

    it 'lists the base routes and warns once when the API cannot be built, and still raises on a request' do
      warning = /\AGrape: #<Class:0x\h+>\.routes lists the routes declared without a configuration, because the API cannot be served by itself: NoMethodError: undefined method .to_sym. for nil.*\n\z/
      listed = nil

      expect { listed = finished(Array.new(8) { Thread.new { api.routes.map(&:path) } }) }.to output(warning).to_stderr
      expect(listed).to all(eq ['/static(.:format)'])
      expect { status_of(api, '/static') }.to raise_error(NoMethodError)
      expect { api.compile! }.to raise_error(NoMethodError)
      expect { api.new }.to raise_error(NoMethodError)
      expect { api.recognize_path('/static') }.to raise_error(NoMethodError)
      runs = 0
      api.mounted { runs += 1 }
      expect(runs).to eq 0
      api.configure[:path] = 'found'

      expect { expect(api.routes.map(&:path)).to contain_exactly('/static(.:format)', '/found(.:format)') }.not_to output.to_stderr
      expect(status_of(api, '/found')).to eq 200
    end
  end

  it 'restores the configuration of an API whose block raises' do
    api = Class.new(described_class) { get(:read) { "read #{configuration[:key]}" } }

    expect { api.namespace(:broken) { raise ArgumentError, 'broken' } }.to raise_error(ArgumentError)
    expect(Rack::MockRequest.new(api).get('/read').body).to eq 'read '
  end
end
