# frozen_string_literal: true

# From Grape 5.0, a method named like a DSL method runs in place of Grape's when
# it is on an API's superclass or in a module the API extends.
describe Grape::API do
  let(:warnings) { [] }
  let(:mod) { Module.new { def before(*) = nil } }

  around do |example|
    behavior = Grape.deprecator.behavior
    Grape.deprecator.behavior = ->(message, *) { warnings << message }
    example.run
  ensure
    Grape.deprecator.behavior = behavior
  end

  def declare_on(api)
    api.before { error!('no', 401) }
    api.get(:secret) { 'secret' }
  end

  def statuses(api)
    [api, Class.new(described_class) { mount api }].map { |served| Rack::MockRequest.new(served).get('/secret').status }
  end

  shared_examples 'an API that ignores the method and warns' do
    it 'runs its filter, served directly and mounted' do
      declare_on(api)

      expect(statuses(api)).to eq([401, 401])
      expect(warnings).to contain_exactly(a_string_including("Grape ignores `#{ignored}` when #{api} calls `before`."))
    end
  end

  shared_examples 'an API without a warning' do
    it 'runs its filter, served directly and mounted' do
      declare_on(api)

      expect(statuses(api)).to eq([401, 401])
      expect(warnings).to be_empty
    end
  end

  context 'when the API defines its own .method' do
    let(:api) do
      Class.new(described_class) do
        def self.method = :get
      end
    end

    it_behaves_like 'an API without a warning'
  end

  context 'when a superclass has the method' do
    let(:superclass) { Class.new(described_class) { def self.before(*) = nil } }
    let(:api) { Class.new(Class.new(superclass)) }
    let(:ignored) { "#{superclass}.before" }

    it_behaves_like 'an API that ignores the method and warns'

    context 'when the API has one too, which calls super' do
      before { api.define_singleton_method(:before) { |&filter| super() { instance_exec(&filter) } } }

      it_behaves_like 'an API that ignores the method and warns'
    end
  end

  context 'when a module has it' do
    let(:ignored) { "#{mod}#before" }

    context 'when the API extends the module' do
      let(:api) { Class.new(described_class).extend(mod) }

      it_behaves_like 'an API that ignores the method and warns'

      context 'when the module also defines #method' do
        let(:mod) do
          Module.new do
            def method = :get
            def before(*) = nil
          end
        end

        it_behaves_like 'an API that ignores the method and warns'
      end

      context "when the API's singleton class prepends one too, which calls super" do
        before { api.singleton_class.prepend(Module.new { def before(&filter) = super { instance_exec(&filter) } }) }

        it_behaves_like 'an API that ignores the method and warns'
      end
    end

    context 'when the method is private' do
      let(:mod) { Module.new { private def before(*) = nil } }
      let(:api) { Class.new(described_class).extend(mod) }

      it_behaves_like 'an API that ignores the method and warns'
    end

    context "when the API's singleton class includes the module" do
      let(:api) do
        api = Class.new(described_class)
        api.singleton_class.include(mod)
        api
      end

      it_behaves_like 'an API that ignores the method and warns'
    end

    context 'when the superclass extends the module' do
      let(:api) { Class.new(Class.new(described_class).extend(mod)) }

      it_behaves_like 'an API that ignores the method and warns'
    end

    context "when the superclass's singleton class prepends the module" do
      let(:api) do
        superclass = Class.new(described_class)
        superclass.singleton_class.prepend(mod)
        Class.new(superclass)
      end

      it_behaves_like 'an API that ignores the method and warns'
    end
  end

  context 'when only the API has the method' do
    let(:api) do
      Class.new(described_class) do
        def self.before(&filter) = super { instance_exec(&filter) }
      end
    end

    it_behaves_like 'an API without a warning'
  end

  context "when only a module the API's singleton class prepends has it" do
    let(:mod) { Module.new { def before(&filter) = super { instance_exec(&filter) } } }
    let(:api) do
      api = Class.new(described_class)
      api.singleton_class.prepend(mod)
      api
    end

    it_behaves_like 'an API without a warning'
  end

  context 'when the API does not call it' do
    let(:api) { Class.new(described_class).extend(Module.new { def after(*) = nil }) }

    it_behaves_like 'an API without a warning'
  end

  context 'when only Kernel has it' do
    let(:api) { Class.new(Class.new(described_class)) { format :txt } }

    it_behaves_like 'an API without a warning'
  end

  it 'warns once of a method several APIs hide' do
    superclass = Class.new(described_class) do
      def self.get(path, ...) = super("v1/#{path}", ...)
      def self.post(path, ...) = super("v1/#{path}", ...)
    end
    Array.new(2) { Class.new(superclass) }.each do |api|
      api.get(:first)
      api.get(:second)
      api.post(:first)
    end

    expect(warnings).to contain_exactly(a_string_including("`#{superclass}.get`"), a_string_including("`#{superclass}.post`"))
  end

  it 'warns once for each hidden implementation that super could reach' do
    inner = Module.new { def get(path, ...) = super("inner/#{path}", ...) }
    outer = Module.new { def get(path, ...) = super("outer/#{path}", ...) }
    api = Class.new(described_class).extend(inner).extend(outer)
    api.get(:orders) { 'orders' }
    api.get(:items)

    expect(Rack::MockRequest.new(api).get('/orders')).to have_attributes(status: 200, body: 'orders')
    expect(warnings).to match([a_string_including("`#{outer}#get`"), a_string_including("`#{inner}#get`")])
  end

  it 'still checks a superclass behind an override already reported on another API' do
    Class.new(described_class).extend(mod).before { nil }
    superclass = Class.new(described_class) { def self.before(*) = nil }
    Class.new(Class.new(superclass)).extend(mod).before { nil }

    expect(warnings).to match([a_string_including("`#{mod}#before`"), a_string_including("`#{superclass}.before`")])
  end

  it 'warns after a silenced call to the same hidden method' do
    Grape.deprecator.silence { Class.new(described_class).extend(mod).before { nil } }
    api = Class.new(described_class).extend(mod)
    api.before { nil }

    expect(warnings).to contain_exactly(a_string_including("`#{mod}#before` when #{api} calls"))
  end

  it 'keeps raising on a retry and on another API that hides the same method' do
    Grape.deprecator.behavior = :raise
    api = Class.new(described_class).extend(mod)
    other = Class.new(described_class).extend(mod)

    [api, api, other].each do |target|
      expect { target.before { nil } }.to raise_error(ActiveSupport::DeprecationException, /#before/)
    end
  end

  it 'answers a read of a hidden setting without a warning' do
    readers = Module.new do
      def logger = :hidden
      def route_setting(_key) = :hidden
    end
    api = Class.new(described_class).extend(readers)

    expect([api.logger, api.route_setting(:description)]).to match([an_instance_of(Logger), nil])
    expect(warnings).to be_empty
  end

  it 'points at the call' do
    caller = nil
    Grape.deprecator.behavior = ->(_message, callstack, *) { caller = callstack.first }
    Class.new(described_class).extend(mod).before { nil }

    expect(caller).to have_attributes(path: __FILE__, lineno: __LINE__ - 2)
  end
end
