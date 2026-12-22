# frozen_string_literal: true

describe Grape::API do
  def get_from(api, path, authorized: false)
    session = Rack::Test::Session.new(api)
    session.basic_authorize('admin', 'secret') if authorized
    session.get(path)
  end

  def status_of(api, path = '/secret', **)
    get_from(api, path, **).status
  end

  def body_of(api, path)
    get_from(api, path, authorized: true).body
  end

  def mounting(api, **)
    Class.new(described_class) { mount api, ** }
  end

  def finished(*threads)
    threads.map { |thread| thread.join(5) ? thread.value : :stuck }
  ensure
    threads.each(&:kill)
  end

  def middleware
    Class.new(Grape::Middleware::Base) do
      define_method(:initialize) do |*args, **options|
        super(*args, **options)
        yield
      end
    end
  end

  # An API that asks for credentials when configured with secure: true.
  let(:secured) do
    Class.new(described_class) do
      given(configuration[:secure]) { http_basic { true } }
      get(:secret) { 'secret' }
    end
  end

  # An API that asks for credentials unless configured with public: true.
  let(:closed) do
    Class.new(described_class) do
      mounted { http_basic { true } unless configuration[:public] }
      get(:secret) { 'secret' }
    end
  end

  forms = {
    'a lazy argument' => proc { http_basic(realm: configuration[:realm]) { true } },
    'given' => proc { given(configuration[:realm]) { http_basic(realm: 'R') { true } } },
    'a mounted block' => proc { mounted { http_basic(realm: configuration[:realm]) { true } if configuration[:realm] } }
  }
  subclass = ->(api) { Class.new(api) { get(:secret) { 'sub' } } }
  mount = ->(api, **options) { Class.new(Grape::API) { mount api, **options } }
  shapes = {
    'served directly' => ->(api) { api },
    'mounted' => mount,
    'mounted with an unrelated with:' => ->(api) { mount.call(api, with: { other: 1 }) },
    'subclassed' => subclass,
    'subclassed and mounted' => ->(api) { mount.call(subclass.call(api)) },
    'mounted two deep' => ->(api) { mount.call(mount.call(api)) }
  }
  orders = {
    'before it is' => nil,
    'after it is' => proc {},
    'after the routes are listed of the API' => :routes.to_proc,
    'after a request to the API' => proc { |app| Rack::Test::Session.new(app).get('/secret') }
  }

  forms.each do |form, declaration|
    shapes.each do |shape, build|
      orders.each do |order, before_configuring|
        # Already fixed on master: an API served directly reads a value configured before its first use.
        next if shape == 'served directly' && order.end_with?('it is')

        it "asks for credentials declared with #{form} from a value configured #{order} #{shape}" do
          api = Class.new(described_class) do
            instance_exec(&declaration)
            get(:secret) { 'secret' }
          end
          api.configure { |config| config[:realm] = 'R' } unless before_configuring
          app = build.call(api)
          if before_configuring
            before_configuring.call(app)
            api.configure { |config| config[:realm] = 'R' }
          end

          response = get_from(app, '/secret')
          expect([response.status, response.headers['www-authenticate']]).to eq [401, 'Basic realm="R"']
          expect(status_of(app, authorized: true)).to eq 200
        end
      end
    end
  end

  {
    'configure[:key] = value' => ->(api) { api.configure[:secure] = true },
    'configuration[:key] = value' => ->(api) { api.configuration[:secure] = true },
    'a nested configuration[:a][:b] = value' => ->(api) { api.configuration[:auth][:secure] = true }
  }.each do |write, writing|
    it "applies #{write} made after a request, wherever the API runs" do
      api = Class.new(described_class) do
        mounted { http_basic { true } if configuration[:secure] || configuration[:auth][:secure] }
        get(:secret) { 'secret' }
      end
      api.configure { |config| config[:auth] = { secure: false } }
      apps = [api, mounting(api), Class.new(api) { get(:secret) { 'sub' } }]
      expect(apps.map { |app| status_of(app) }).to eq [200, 200, 200]

      writing.call(api)

      expect(apps.map { |app| status_of(app) }).to eq [401, 401, 401]
    end
  end

  it 'reads a with: key over the configured one, nil and false included, and the other keys from the API' do
    api = Class.new(described_class) { get(:read) { configuration.to_h.to_json } }
    api.configure { |config| config.evaluate.merge!(a: 1, h: { x: 1 }) }

    expect(body_of(mounting(api, with: { h: { y: 2 } }), '/read')).to eq '{"a":1,"h":{"y":2}}'
    secured.configure { |config| config[:secure] = true }
    expect([{}, { with: { secure: false } }, { with: { secure: nil } }].map { |options| status_of(mounting(secured, **options)) }).to eq [401, 200, 200]
  end

  it 'leaves the configured value in place of a with: key forwarded from an API that does not hold it' do
    secured.configure { |config| config[:secure] = true }
    api = secured
    forwarding = -> { Class.new(described_class) { mount api, with: { secure: configuration[:secure] } } }

    expect(status_of(forwarding.call)).to eq 401
    expect(status_of(Class.new(described_class) { mount({ api => '/' }, { with: { secure: configuration[:secure] } }) })).to eq 401
    # A declaration made after the mount mounts the API again.
    declaring = forwarding.call
    declaring.get(:other) { 'other' }
    expect(status_of(declaring)).to eq 401
    [nil, false].each do |held|
      root = forwarding.call
      root.configure { |config| config[:secure] = held }
      expect(status_of(root)).to eq 200
    end
  end

  it 'passes a with: key read at an index the mounting API holds, false included, and not one past the Array' do
    statuses = [[false], [], nil].map do |flags|
      api = Class.new(described_class) do
        given(configuration[:secure]) { http_basic { true } }
        get(:secret) { 'secret' }
      end
      api.configure { |config| config[:secure] = true }
      root = Class.new(described_class)
      root.configure { |config| config[:flags] = flags } if flags
      root.mount api, with: { secure: root.configuration[:flags][0] }
      status_of(root)
    end

    expect(statuses).to eq [200, 401, 401]
  end

  it 'passes a with: key read with a Range from an Array the mounting API holds' do
    api = Class.new(described_class) { get(:read) { configuration[:hosts].to_json } }
    api.configure { |config| config[:hosts] = %w[default] }
    root = Class.new(described_class)
    root.configure { |config| config[:hosts] = %w[a b c] }
    root.mount api, with: { hosts: root.configuration[:hosts][0..1] }

    expect(body_of(root, '/read')).to eq '["a","b"]'
  end

  it 'lets go of the instances a write replaces, and of the APIs mounted in them' do
    inner = Class.new(described_class) { get(:inner) { 'inner' } }
    api = Class.new(described_class) do
      mounted { get(:secret) { 'secret' } }
      mount inner
    end
    root = mounting(api)
    # Mounts the API again, in place of the mount above.
    root.get(:other) { 'other' }

    counts = Array.new(3) do |n|
      api.configure { |config| config[:n] = n }
      expect([status_of(api), status_of(root)]).to eq [200, 200]
      [api.instances.size, inner.instances.size]
    end

    expect(counts).to eq [[4, 5]] * 3
  end

  it 'applies a write to an API mounted in one that serves from an instance of its own' do
    # A mounted block has the mounting API serve from an instance built for it.
    root = Class.new(described_class) { mounted { get(:root) { 'root' } } }
    root.mount secured
    expect(status_of(root)).to eq 200

    secured.configure { |config| config[:secure] = true }

    expect(status_of(root)).to eq 401
  end

  context 'with a Grape::API::Instance that mounts the API' do
    let(:instance_root) { Class.new(Grape::API::Instance) }

    before do
      stub_const('Secured', secured)
      stub_const('InstanceRoot', instance_root)
    end

    def write_secure
      secured.configure { |config| config[:secure] = true }
    end

    it 'refuses a write after the Instance mounted the API, and changes nothing' do
      instance_root.mount(secured)
      expect(status_of(instance_root)).to eq 200

      expect { write_secure }.to raise_error(
        Grape::Exceptions::ConfigureAfterInstanceMount,
        /InstanceRoot inherits Grape::API::Instance, which mounted Secured before the configuration of Secured was written/
      )

      expect([status_of(secured), status_of(instance_root)]).to eq [200, 200]
      expect(secured.configure.evaluate).to be_empty
    end

    it 'refuses a write through configuration[]=' do
      instance_root.mount(secured)

      expect { secured.configure[:secure] = true }.to raise_error(Grape::Exceptions::ConfigureAfterInstanceMount)
      expect(status_of(secured)).to eq 200
    end

    it 'refuses a nested write' do
      secured.configure { |config| config[:db] = { host: 'a' } }
      instance_root.mount(secured)

      expect { secured.configure { |config| config[:db][:host] = 'b' } }
        .to raise_error(Grape::Exceptions::ConfigureAfterInstanceMount)
    end

    it 'names the Grape::API in between that the Instance mounted' do
      stub_const('Middle', mounting(secured))
      instance_root.mount(Middle)

      expect { write_secure }.to raise_error(
        Grape::Exceptions::ConfigureAfterInstanceMount,
        /which mounted Middle before the configuration of Secured was written.*Write the configuration of Secured before InstanceRoot mounts Middle/
      )
    end

    it 'names the subclass of the API that the Instance mounted' do
      stub_const('Sub', Class.new(secured))
      instance_root.mount(Sub)

      expect { write_secure }.to raise_error(Grape::Exceptions::ConfigureAfterInstanceMount, /which mounted Sub before/)
    end

    it 'refuses a write to an API mounted with a with: in a namespace' do
      secured = self.secured
      instance_root.namespace(:n) { mount secured, with: { secure: false } }

      expect { write_secure }.to raise_error(Grape::Exceptions::ConfigureAfterInstanceMount)
    end

    it 'refuses a write to an API that a mounted block mounts' do
      secured = self.secured
      instance_root.mounted { mount secured }

      expect { write_secure }.to raise_error(Grape::Exceptions::ConfigureAfterInstanceMount)
    end

    it 'applies a write made before the Instance mounts the API' do
      write_secure
      instance_root.mount(secured)

      expect(status_of(instance_root)).to eq 401
    end

    it 'applies a write to an API that only a Grape::API mounts' do
      root = mounting(secured)
      write_secure

      expect(status_of(root)).to eq 401
    end

    it 'applies a write to an API that the Instance does not mount' do
      instance_root.mount(Class.new(described_class) { get(:other) { 'other' } })
      write_secure

      expect(status_of(secured)).to eq 401
    end

    it 'refuses a write a configure block makes through evaluate, and takes it back' do
      instance_root.mount(secured)

      expect { secured.configure { |config| config.evaluate[:secure] = true } }
        .to raise_error(Grape::Exceptions::ConfigureAfterInstanceMount)

      expect([status_of(secured), status_of(instance_root)]).to eq [200, 200]
      expect(secured.configure.evaluate).to be_empty
    end

    it 'runs a configure block that writes nothing' do
      instance_root.mount(secured)

      expect { secured.configure { |config| config[:secure] } }.not_to raise_error
    end

    it 'takes back a write during which the Instance mounts the API' do
      root = instance_root
      api = secured
      # Stands for another thread: the Hash asks the key for its hash as it stores it.
      key = Object.new
      key.define_singleton_method(:hash) do
        root.mount(api) if root.endpoints.empty?
        super()
      end

      expect { secured.configure[key] = true }.to raise_error(Grape::Exceptions::ConfigureAfterInstanceMount)
      expect(secured.configure.evaluate).to be_empty
    end

    it 'takes back what a configure block wrote through evaluate before it raised' do
      instance_root.mount(secured)

      expect do
        secured.configure do |config|
          config.evaluate[:secure] = true
          raise ArgumentError
        end
      end.to raise_error(ArgumentError)
      expect(secured.configure.evaluate).to be_empty
    end

    it 'raises when the block that wrote through evaluate leaves with break' do
      instance_root.mount(secured)

      expect do
        secured.configure do |config|
          config.evaluate[:secure] = true
          break
        end
      end.to raise_error(Grape::Exceptions::ConfigureAfterInstanceMount)
      expect(secured.configure.evaluate).to be_empty
    end

    it 'refuses a write made while the Instance is still mounting the API' do
      writes = [-> { Thread.new { secured.configure { |config| config[:secure] = true } }.join }]
      # Runs as the mount is built, once it holds its copy of the configuration.
      secured.mounted { writes.pop&.call }

      expect { instance_root.mount(secured) }.to raise_error(Grape::Exceptions::ConfigureAfterInstanceMount)
    end

    it 'applies a write once the Instance is reset and its mount collected', if: RUBY_ENGINE == 'ruby' do
      root = instance_root
      api = secured
      Thread.new do
        root.mount(api)
        root.reset!
      end.join
      GC.start
      write_secure

      expect(status_of(secured)).to eq 401
    end

    it 'refuses a write after a reset of the Instance that goes on serving the API' do
      instance_root.mount(secured)
      expect(status_of(instance_root)).to eq 200
      instance_root.reset!

      expect { write_secure }.to raise_error(Grape::Exceptions::ConfigureAfterInstanceMount)
      expect(status_of(instance_root)).to eq 200
    end

    it 'applies a write once the Instance is garbage-collected', if: RUBY_ENGINE == 'ruby' do
      api = secured
      Thread.new { Class.new(Grape::API::Instance).mount(api) }.join
      GC.start
      write_secure

      expect(status_of(secured)).to eq 401
    end

    it 'raises out of a request that writes, without a word to the client' do
      api = secured
      instance_root.mount(secured)
      writer = Class.new(described_class) { get(:secret) { api.configure[:secure] = true } }

      expect { status_of(writer) }.to raise_error(Grape::Exceptions::ConfigureAfterInstanceMount)
    end
  end

  context 'with a compiled API the application holds' do
    def write_secure
      secured.configure { |config| config[:secure] = true }
    end

    it 'serves each write from the objects new and compile! returned' do
      held = [secured.new, secured.compile!]
      statuses = [held.map { |app| status_of(app) }]
      write_secure
      statuses << held.map { |app| status_of(app) }
      secured.configure { |config| config[:secure] = false }
      statuses << held.map { |app| status_of(app) }

      expect(statuses).to eq [[200, 200], [401, 401], [200, 200]]
    end

    it 'serves a write from the object compile! returned before the API declared more' do
      root = mounting(secured)
      held = root.compile!
      root.get(:other) { 'other' }
      write_secure

      expect(status_of(held)).to eq 401
    end

    it 'serves an API whose own call runs the object new returned' do
      api = Class.new(described_class) do
        get(:secret) { 'secret' }

        def self.call(env)
          (@app ||= new).call(env)
        end
      end

      expect(status_of(api)).to eq 200
    end

    it 'serves a write from the objects of an API mounting the one written' do
      root = mounting(secured)
      held = [root.new, root.compile!]
      write_secure

      expect(held.map { |app| status_of(app) }).to eq [401, 401]
    end
  end

  it 'reads the values of a subclass over those of its superclass' do
    secured.configure { |config| config[:secure] = true }
    open = Class.new(secured) { get(:secret) { 'open' } }
    open.configure { |config| config[:secure] = false }
    below = Class.new(open) { get(:secret) { 'below' } }
    sibling = Class.new(secured) { get(:secret) { 'sibling' } }

    expect([open, mounting(open), below, sibling, secured].map { |app| status_of(app) }).to eq [200, 200, 200, 401, 401]
  end

  it 'keeps the with: of a mount out of the API, and a write to the API out of the mount' do
    api = Class.new(described_class) do
      mounted { http_basic { true } unless configuration[:public] }
      get(mounted { configuration[:path] || 'secret' }) { 'secret' }
    end
    open = mounting(api, with: { public: true, path: 'open' })

    expect(status_of(open, '/open')).to eq 200
    expect([api, mounting(api), Class.new(api) { get(:secret) { 'sub' } }].map { |app| status_of(app) }).to eq [401, 401, 401]
    api.configuration[:path] = 'renamed'
    expect([status_of(api, '/renamed'), status_of(open, '/open'), status_of(open, '/renamed')]).to eq [401, 200, 404]
  end

  it 'keeps what a route writes in the instance that served it' do
    api = Class.new(described_class) do
      get(:write) { configuration[:public] = true }
      get(:push) { (configuration[:list] << 'x').join }
    end
    sub = Class.new(closed) { get(:secret) { 'sub' } }
    closed.configure { |config| config[:list] = ['a'] }
    closed.get(:push) { (configuration[:list] << 'x').join }

    expect(status_of(api, '/write')).to eq 200
    expect(api.configuration[:public].evaluate).to be_nil
    expect([body_of(mounting(closed), '/push'), body_of(mounting(closed), '/push'), body_of(closed, '/push')]).to eq %w[ax ax ax]
    expect(closed.configuration[:list].evaluate).to eq ['a']
    expect(status_of(sub)).to eq 401
  end

  it 'has a subclass already built run what its superclass declares later' do
    superclass = Class.new(described_class) { mounted { default_format :txt } }
    sub = Class.new(superclass) { get(:secret) { 'sub' } }
    expect(sub.routes.size).to eq 1
    expect(status_of(sub)).to eq 200

    superclass.mounted { http_basic { true } }

    expect(status_of(sub)).to eq 401
  end

  it 'lets a mounted block use another API' do
    other = Class.new(described_class) { mounted { get(:other) { 'other' } } }
    api = Class.new(described_class) do
      mounted { other.routes && other.compile! }
      get(:secret) { 'secret' }
    end

    expect(status_of(api)).to eq 200
  end

  %i[compile! new call recognize_path].each do |method|
    it "raises when a mounted block calls #{method} on its own API" do
      api = Class.new(described_class)
      api.mounted { api.public_send(method, *([{}] if method == :call), *(['/'] if method == :recognize_path)) }

      expect { api.compile! }.to raise_error(RuntimeError, /is being built/)
      expect { api.compile! }.to raise_error(RuntimeError, /is being built/)
    end
  end

  it 'raises when a middleware compiles the API it is used in as it is built' do
    api = Class.new(described_class) { get(:secret) { 'secret' } }
    api.use(middleware { api.compile! })

    expect { status_of(api) }.to raise_error(RuntimeError, /is being compiled/)
  end

  it 'does not have a build and a compilation wait for each other' do
    building = Queue.new
    compiling = Queue.new
    other = Class.new(described_class) { mounted { get(:other) { 'other' } } }
    built = Class.new(described_class) do
      mounted do
        building << true
        compiling.pop(timeout: 0.5)
        other.compile!
      end
      get(:secret) { 'secret' }
    end
    compiled = Class.new(described_class) { get(:y) { 'y' } }
    compiled.use(middleware do
      compiling << true
      Thread.pass
      other.routes
    end)

    expect(finished(Thread.new { status_of(built) }, Thread.new { building.pop && compiled.compile! && :compiled })).to eq [200, :compiled]
  end

  it 'takes no lock in the body of a new API class, which a build that autoloads the class holds' do
    locked = Queue.new
    holder = Thread.new do
      Grape::API::Instance.singleton_class::LOCK.synchronize do
        locked << true
        sleep
      end
    end
    locked.pop
    declared = Thread.new do
      Class.new(described_class) do
        mounted { http_basic { true } }
        configure { |config| config[:key] = 1 }
      end && :declared
    end

    expect(finished(declared, holder).first).to eq :declared
  end

  it 'builds an API once for the first requests after a write' do
    builds = 0
    root = Class.new(described_class) do
      mounted { builds += 1 }
    end
    root.mount secured
    secured.configure { |config| config[:secure] = true }

    expect(finished(*Array.new(8) { Thread.new { status_of(root) } }).uniq).to eq [401]
    expect(builds).to eq 1
  end

  it 'lists the routes declared without a configuration, and warns once, where the API cannot be built' do
    api = Class.new(described_class) do
      mounted { get configuration[:path].to_sym }
      get(:plain) { 'plain' }
    end

    paths = nil
    expect { paths = Array.new(2) { api.routes.map(&:path) } }.to output(/\AGrape: .*cannot be served by itself: NoMethodError: [^\n]*\n\z/).to_stderr
    expect(paths).to eq [['/plain(.:format)']] * 2
    [-> { status_of(api, '/plain') }, -> { api.compile! }, -> { api.new }, -> { api.recognize_path('/plain') }].each do |use|
      expect(&use).to raise_error(NoMethodError)
    end
    api.configure { |config| config[:path] = 'given' }
    expect { paths = api.routes.map(&:path) }.not_to output.to_stderr
    expect(paths).to eq ['/given(.:format)', '/plain(.:format)']
  end

  it 'builds again on the next call to routes, and lists every route once what stopped the build is gone' do
    ready = false
    api = Class.new(described_class) do
      mounted do
        raise ArgumentError, 'not ready' unless ready

        get(:late) { 'late' }
      end
      get(:plain) { 'plain' }
    end

    expect { expect(api.routes.map(&:path)).to eq ['/plain(.:format)'] }.to output(/ArgumentError: not ready/).to_stderr
    ready = true
    expect { expect(api.routes.map(&:path)).to eq ['/late(.:format)', '/plain(.:format)'] }.not_to output.to_stderr
  end

  it 'still declares on a mount after one of its blocks raised' do
    api = Class.new(described_class)
    root = mounting(api, with: { path: 'late', broken: true })

    expect { api.mounted { raise ArgumentError, 'broken' if configuration[:broken] } }.to raise_error(ArgumentError)
    api.get(api.configuration[:path]) { 'late' }
    expect(status_of(root, '/late')).to eq 200
  end

  it 'applies a write made while another thread builds a mount' do
    secured.configure { |config| config[:list] = [] }
    reading = Queue.new
    written = Queue.new
    # An instance copies the Array with +map+ once it has read the configuration.
    secured.configuration[:list].evaluate.define_singleton_method(:map) do |&block|
      reading << true if reading.empty? && written.empty?
      written.pop(timeout: 1) unless Thread.current == Thread.main
      super(&block)
    end
    api = secured
    mounter = Thread.new { mounting(api) }
    # Fails, rather than pass without the race, if the copy stops going through +map+.
    expect(reading.pop(timeout: 5)).to be true
    secured.configure { |config| config[:secure] = true }
    written << true

    expect(status_of(finished(mounter).first)).to eq 401
  end

  it 'does not settle on the base instance when a write lands as the first request does, and the build then raises' do
    api = Class.new(described_class) do
      namespace(:n) do
        raise ArgumentError, 'broken' if configuration[:broken]

        get(:secret) { 'secret' }
      end
    end
    written = false
    # The API looks twice at whether its base instance can serve it. This writes between the two.
    first_look = TracePoint.new(:return) do |trace|
      next if written || trace.method_id != :serve_base_instance?

      written = true
      api.configuration[:broken] = true
    end

    first_look.enable { expect { status_of(api, '/n/secret') }.to raise_error(ArgumentError) }
    expect(written).to be true
    expect { status_of(api, '/n/secret') }.to raise_error(ArgumentError)
  end

  it 'applies a write made while another thread defines a subclass' do
    defining = Queue.new
    written = Queue.new
    secured.define_singleton_method(:inherited) do |api|
      defining << true
      written.pop(timeout: 1)
      super(api)
    end
    definer = Thread.new { Class.new(secured) { get(:secret) { 'sub' } } }
    defining.pop
    secured.configure { |config| config[:secure] = true }
    written << true

    expect(status_of(finished(definer).first)).to eq 401
  end

  it 'keeps what a namespace block declared from a key that is removed afterwards' do
    declaration = proc do
      namespace(:n) do
        http_basic { true } unless configuration[:public]
        get(:secret) { 'secret' }
      end
    end
    base = Class.new(described_class)
    base.configure { |config| config[:public] = true }
    apps = [base, Class.new(base)].each { |api| api.instance_exec(&declaration) }
    expect(apps.map { |app| status_of(app, '/n/secret') }).to eq [200, 200]

    base.configure { |config| config.evaluate.delete(:public) }

    expect(apps.map { |app| status_of(app, '/n/secret') }).to eq [401, 401]
  end

  it 'stops asking for credentials in mounts and subclasses of an API configured with a key that turns them off' do
    sub = Class.new(closed) { get(:secret) { 'sub' } }
    apps = [closed, mounting(closed), sub, mounting(sub)]
    expect(apps.map { |app| status_of(app) }).to eq [401, 401, 401, 401]

    closed.configure { |config| config[:public] = true }

    expect(apps.map { |app| status_of(app) }).to eq [200, 200, 200, 200]
    expect(status_of(mounting(closed, with: { public: false }))).to eq 401
  end

  it 'does not build an API that is never configured again' do
    builds = 0
    api = Class.new(described_class) do
      mounted { builds += 1 }
      get(:secret) { 'secret' }
    end
    root = mounting(api)
    Class.new(api)

    expect([status_of(root), root.routes.size, status_of(root), status_of(api), status_of(api)]).to eq [200, 1, 200, 200, 200]
    expect(builds).to eq 2
  end
end
