# frozen_string_literal: true

describe Grape::Middleware::Stack::Middleware do
  let(:middleware_class) { Class.new }
  let(:foo_middleware) { Class.new }
  let(:bar_middleware) { Class.new }

  describe '#==' do
    it 'compares equal to another Middleware wrapping the same class' do
      first = described_class.new(foo_middleware, [], nil)
      second = described_class.new(foo_middleware, [42], proc {})
      expect(first).to eq(second)
    end

    it 'compares unequal to another Middleware wrapping a different class' do
      first = described_class.new(foo_middleware, [], nil)
      second = described_class.new(bar_middleware, [], nil)
      expect(first).not_to eq(second)
    end
  end

  describe '#build' do
    def built(middleware_class, *args, &block)
      builder = Rack::Builder.new
      described_class.new(middleware_class, args, block).build(builder)
      builder.run(->(_env) {})
      builder.to_app
    end

    let(:keyword_middleware) do
      Class.new do
        attr_reader :received

        def initialize(_app, name = nil, key: nil, &block)
          @received = [name, key, block]
        end
      end
    end

    let(:options_middleware) do
      Class.new do
        attr_reader :received

        def initialize(_app, options = {})
          @received = options
        end
      end
    end

    it 'hands a trailing Hash over as keywords, after the positional arguments and with the block' do
      block = proc {}
      expect(built(keyword_middleware, 'name', { key: 1 }, &block).received).to eq(['name', 1, block])
    end

    it 'hands a trailing Hash over to an initialize that takes an options Hash' do
      expect(built(options_middleware, { key: 1, 'other' => 2 }).received).to eq(key: 1, 'other' => 2)
    end

    it 'hands arguments without a trailing Hash over as they are' do
      expect(built(keyword_middleware, 'name').received).to eq(['name', nil, nil])
    end
  end

  describe '#inspect' do
    it "returns the wrapped class's #to_s" do
      expect(described_class.new(foo_middleware, [], nil).inspect).to eq(foo_middleware.to_s)
    end
  end

  describe '#hash' do
    it 'matches for two entries wrapping the same class' do
      one = described_class.new(middleware_class, [], nil)
      another = described_class.new(middleware_class, [], nil)
      expect(one.hash).to eq another.hash
    end

    # #== also accepts the wrapped class itself, so it has to hash alike.
    it 'matches the wrapped class' do
      expect(described_class.new(middleware_class, [], nil).hash).to eq middleware_class.hash
    end
  end
end
