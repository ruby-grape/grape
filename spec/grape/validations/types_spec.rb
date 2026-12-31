# frozen_string_literal: true

describe Grape::Validations::Types do
  let(:foo_type) do
    Class.new do
      def self.parse(_); end
    end
  end
  let(:bar_type) do
    Class.new do
      def self.parse; end
    end
  end

  describe '::primitive?' do
    [
      Integer, Float, Numeric, BigDecimal,
      Grape::API::Boolean, String, Symbol,
      Date, DateTime, Time
    ].each do |type|
      it "recognizes #{type} as a primitive" do
        expect(described_class).to be_primitive(type)
      end
    end

    it 'identifies unknown types' do
      expect(described_class).not_to be_primitive(Object)
      expect(described_class).not_to be_primitive(foo_type)
    end
  end

  describe '::structure?' do
    [
      Hash, Array, Set
    ].each do |type|
      it "recognizes #{type} as a structure" do
        expect(described_class).to be_structure(type)
      end
    end
  end

  describe '::special?' do
    [
      JSON, Array[JSON], File, Rack::Multipart::UploadedFile
    ].each do |type|
      it "provides special handling for #{type.inspect}" do
        expect(described_class).to be_special(type)
      end
    end
  end

  describe 'special types' do
    subject { described_class::SPECIAL[type] }

    context 'when JSON' do
      let(:type) { JSON }

      it { is_expected.to eq(Grape::Validations::Types::Json) }
    end

    context 'when Array[JSON]' do
      let(:type) { Array[JSON] }

      it { is_expected.to eq(Grape::Validations::Types::JsonArray) }
    end

    context 'when File' do
      let(:type) { File }

      it { is_expected.to eq(Grape::Validations::Types::File) }
    end

    context 'when Rack::Multipart::UploadedFile' do
      let(:type) { Rack::Multipart::UploadedFile }

      it { is_expected.to eq(Grape::Validations::Types::File) }
    end
  end

  describe '::custom?' do
    it 'returns false if the type does not respond to :parse' do
      expect(described_class).not_to be_custom(Object)
    end

    it 'returns true if the type responds to :parse with one argument' do
      expect(described_class).to be_custom(foo_type)
    end

    it 'returns false if the type\'s #parse method takes other than one argument' do
      expect(described_class).not_to be_custom(bar_type)
    end
  end

  describe '::declared_check' do
    let(:parsed_type) do
      Class.new do
        def self.parsed?(value) = value == :parsed
      end
    end
    let(:coerced_type) do
      Class.new(parsed_type) do
        def self.coerced?(value) = value == :coerced
      end
    end

    it "is the type's parsed?" do
      check = described_class.declared_check(parsed_type)
      expect([check.call(:parsed), check.call(:other)]).to eq([true, false])
    end

    it "is the type's coerced? ahead of its parsed?" do
      check = described_class.declared_check(coerced_type)
      expect([check.call(:coerced), check.call(:parsed)]).to eq([true, false])
    end

    it 'is nil for a type that declares none' do
      expect(described_class.declared_check(foo_type)).to be_nil
    end
  end

  describe '::build_coercer' do
    it 'caches the result of the build_coercer method' do
      a_coercer = described_class.build_coercer(Array[String])
      b_coercer = described_class.build_coercer(Array[String])
      expect(a_coercer.object_id).to eq(b_coercer.object_id)
    end

    # The element coercer is built eagerly (see ArrayCoercer), so a collection
    # of a type Grape cannot coerce is rejected here -- while the params block
    # is evaluated -- rather than on the first request that supplies the
    # parameter, where it used to surface as a generic 400. See UPGRADING.
    describe 'a collection of an unsupported element type' do
      before { stub_const('UncoercibleType', Class.new) }

      it 'raises for an Array of it' do
        expect { described_class.build_coercer(Array[UncoercibleType]) }
          .to raise_error(ArgumentError, 'type `UncoercibleType` should support coercion via `[]`')
      end

      it 'raises for a Set of it' do
        expect { described_class.build_coercer(Set[UncoercibleType]) }
          .to raise_error(ArgumentError, 'type `UncoercibleType` should support coercion via `[]`')
      end

      it 'raises while the params block is evaluated' do
        expect do
          Class.new(Grape::API) do
            params { requires :foos, type: Array[UncoercibleType] }
            get('/foos') { 'never reached' }
          end
        end.to raise_error(ArgumentError, 'type `UncoercibleType` should support coercion via `[]`')
      end

      # A one-argument `parse` makes it a custom type, which ::custom? accepts
      # and which routes to CustomTypeCollectionCoercer instead of dry-types.
      it 'is accepted once the element type implements a one-argument parse' do
        stub_const('CoercibleType', Class.new { def self.parse(value) = value })

        expect { described_class.build_coercer(Array[CoercibleType]) }.not_to raise_error
      end

      # coerce_with takes over the whole collection, so no element coercer is
      # built and the element type is never looked up.
      it 'is accepted when coerce_with supplies the coercion' do
        expect { described_class.build_coercer(Array[UncoercibleType], method: ->(v) { Array(v) }) }
          .not_to raise_error
      end
    end

    # Coercer instances are shared across requests, so they must be frozen at
    # construction — a request-time lazy ivar write would be a data race and
    # now raises FrozenError instead.
    describe 'returned coercers are frozen' do
      [
        Integer,
        Array[Integer],
        Array[Array[Integer]],
        Set[Integer],
        JSON,
        [Integer, String]
      ].each do |type|
        it "freezes the coercer for #{type.inspect}" do
          expect(described_class.build_coercer(type)).to be_frozen
        end
      end

      it 'freezes a coercer built around a coerce_with method' do
        expect(described_class.build_coercer(Integer, method: ->(v) { Integer(v) })).to be_frozen
      end

      it 'freezes a coercer for a custom type' do
        custom = Class.new do
          def self.parse(value)
            value
          end
        end
        expect(described_class.build_coercer(custom)).to be_frozen
      end

      it 'freezes a directly-built VariantCollectionCoercer' do
        expect(Grape::Validations::Types::VariantCollectionCoercer.new([Integer, String])).to be_frozen
      end

      it 'still coerces through a frozen multiple-type coercer' do
        coercer = described_class.build_coercer([Integer, String])
        expect(coercer.call('10')).to eq(10)
        expect(coercer.call('ten')).to eq('ten')
      end
    end
  end
end
