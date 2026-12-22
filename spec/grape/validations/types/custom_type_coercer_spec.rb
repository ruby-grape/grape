# frozen_string_literal: true

describe Grape::Validations::Types::CustomTypeCoercer do
  describe '#call' do
    it 'asks a type that can also be called for its own check' do
      type = Class.new do
        def self.call(_value) = true
        def self.parsed?(value) = value == 'red'
      end
      coercer = described_class.new(type, ->(val) { val })

      expect(coercer.call('red')).to eq('red')
      expect(coercer.call('pink')).to be_a(Grape::Validations::Types::InvalidValue)
    end

    context 'when the type is a collection of hashes' do
      subject(:coercer) { described_class.new(type, coerce_method) }

      let(:coerce_method) { ->(val) { JSON.parse(val) } }

      context 'with an Array type' do
        let(:type) { Array }

        it 'symbolizes keys of nested hashes' do
          expect(coercer.call('[{"foo":"bar"}]')).to eq([{ foo: 'bar' }])
        end
      end

      context 'with a Set type' do
        let(:type) { Set }
        let(:coerce_method) { ->(val) { Set.new(JSON.parse(val)) } }

        it 'symbolizes keys of nested hashes' do
          expect(coercer.call('[{"foo":"bar"}]')).to eq(Set[{ foo: 'bar' }])
        end
      end

      context 'when the coercion method returns a frozen array' do
        let(:type) { Array }
        let(:coerce_method) { ->(val) { JSON.parse(val).freeze } }

        # The returned array belongs to the user's coercion method and may be
        # frozen or be the input itself, so symbolization must not mutate it.
        it 'symbolizes without mutating the returned array' do
          expect(coercer.call('[{"foo":"bar"}]')).to eq([{ foo: 'bar' }])
        end
      end
    end
  end
end
