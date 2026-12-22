# frozen_string_literal: true

describe Grape::API do
  let(:api) { Class.new(described_class) }
  let(:uses) do
    {
      routes: :routes.to_proc,
      compile!: :compile!.to_proc,
      new: :new.to_proc,
      recognize_path: proc { |used| used.recognize_path('/x') },
      call: proc { |used| Rack::MockRequest.new(used).get('/x') }
    }
  end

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

  %i[routes compile! new recognize_path call].each do |method|
    it "answers 401 when a mounted block declares http_basic after #{method} on another API" do
      use = uses[method]
      other = Class.new(described_class) { mounted { get(:x) { 'other' } } }
      api.mounted do
        use.call(other)
        http_basic { |_user, _password| false }
      end
      api.get(:x) { 'open' }

      expect(status_of(api, '/x')).to eq 401
    end
  end

  %i[compile! new recognize_path call].each do |method|
    it "raises RuntimeError when a mounted block calls #{method} on its own API" do
      use = uses[method]
      api = self.api
      api.mounted { use.call(api) }
      api.get(:x) { 'open' }

      2.times { expect { status_of(api, '/x') }.to raise_error(RuntimeError, /is being built/) }
    end
  end

  it 'answers the routes of the base instance when a mounted block calls routes on its own API' do
    api = self.api
    listed = nil
    api.mounted do
      listed = api.routes.map(&:path)
      http_basic { |_user, _password| false }
    end
    api.get(:x) { 'open' }

    expect(status_of(api, '/x')).to eq 401
    expect(listed).to eq ['/x(.:format)']
  end

  it 'raises RuntimeError when a middleware compiles the API it is used in' do
    api = self.api
    api.use(middleware { api.compile! })
    api.get(:x) { 'open' }

    2.times { expect { status_of(api, '/x') }.to raise_error(RuntimeError, /is being compiled/) }
  end

  it 'builds an API that compiles another one while a compilation lists a third' do
    building = Queue.new
    compiling = Queue.new
    other = Class.new(described_class) { mounted { get(:other) { 'other' } } }
    listed = Class.new(described_class) { mounted { get(:listed) { 'listed' } } }
    api.mounted do
      building << true
      compiling.pop(timeout: 0.5)
      other.compile!
      http_basic { |_user, _password| false }
    end
    api.get(:x) { 'open' }
    armed = false
    compiled = Class.new(described_class)
    compiled.use(middleware do
      next unless armed

      armed = false
      compiling << true
      Thread.pass
      listed.routes
    end)
    compiled.get(:y) { 'y' }
    compiled.compile!
    compiled.change!
    armed = true

    expect(finished([Thread.new { status_of(api, '/x') }, Thread.new { building.pop && compiled.compile! && :compiled }])).to eq [401, :compiled]
  end

  it 'builds one instance for racing first requests, and answers 401 to each' do
    other = Class.new(described_class) { mounted { get(:other) { 'other' } } }
    builds = 0
    api.mounted do
      builds += 1
      other.routes
      Thread.pass
      http_basic { |_user, _password| false }
    end
    api.get(:x) { 'open' }

    expect(finished(Array.new(8) { Thread.new { status_of(api, '/x') } })).to all(eq(401))
    expect(builds).to eq 1
  end

  context 'when a mounted block needs a configuration only a mount supplies' do
    let(:warning) { /\AGrape: #<Class:0x\h+>\.routes lists the routes declared without a configuration, because the API cannot be served by itself: NoMethodError: undefined method .to_sym. for nil\n\z/ }

    before do
      api.get(:static) { 'static' }
      api.mounted { get(configuration[:path].to_sym) { 'configured' } }
    end

    it 'lists the routes of the base instance with one warning under threads, and still raises elsewhere' do
      api = self.api
      listed = nil

      expect { listed = finished(Array.new(8) { Thread.new { api.routes.map(&:path) } }) }.to output(warning).to_stderr
      expect(listed).to all(eq ['/static(.:format)'])
      expect { status_of(api, '/static') }.to raise_error(NoMethodError)
      %i[compile! new recognize_path].each { |method| expect { uses[method].call(api) }.to raise_error(NoMethodError) }
      expect(api.instances.to_a).to eq [api.base_instance]
    end

    it 'lists and serves every route once the API is configured' do
      expect { api.routes }.to output(warning).to_stderr
      api.configure { |config| config[:path] = 'found' }

      expect { expect(api.routes.map(&:path)).to eq ['/static(.:format)', '/found(.:format)'] }.not_to output.to_stderr
      expect(status_of(api, '/found')).to eq 200
    end
  end

  it 'restores the configuration when a block raises' do
    api.get(:read) { "read #{configuration[:key]}" }

    expect { api.namespace(:broken) { raise ArgumentError, 'broken' } }.to raise_error(ArgumentError)
    expect(api.configuration).to be_a(Grape::Util::EndpointConfiguration)
    expect(status_of(api, '/read')).to eq 200
  end
end
