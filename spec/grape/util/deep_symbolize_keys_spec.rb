# frozen_string_literal: true

describe Grape::Util::DeepSymbolizeKeys do
  describe '.call' do
    subject(:symbolized) { described_class.call(value) }

    context 'with Hashes nested in Hashes and Arrays' do
      let(:value) { { 'a' => [[{ 'b' => 1 }], 'c'], 'd' => { 'e' => nil } } }

      it { is_expected.to eq(a: [[{ b: 1 }], 'c'], d: { e: nil }) }

      it 'leaves the value it was given as it was' do
        symbolized
        expect(value).to eq('a' => [[{ 'b' => 1 }], 'c'], 'd' => { 'e' => nil })
      end
    end

    context 'with keys that are not Strings' do
      let(:value) { { a: 1, 2 => { nil => 3 } } }

      it { is_expected.to eq(a: 1, 2 => { nil => 3 }) }
    end

    context 'with a Hash subclass' do
      let(:value) { ActiveSupport::HashWithIndifferentAccess.new('a' => { 'b' => 1 }) }

      it 'answers plain Hashes' do
        expect(symbolized).to eq(a: { b: 1 })
        expect([symbolized.class, symbolized[:a].class]).to eq([Hash, Hash])
      end
    end

    context 'with a leaf' do
      let(:value) { { 'name' => +'leaf' } }

      it 'shares it' do
        expect(symbolized[:name]).to equal(value['name'])
      end
    end

    context 'with neither a Hash nor an Array' do
      let(:value) { 'a' }

      it { is_expected.to equal(value) }
    end
  end
end
