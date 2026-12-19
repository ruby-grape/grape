# frozen_string_literal: true

describe Grape::Util::DeepCopyContainers do
  describe '.call' do
    subject(:copy) { described_class.call(value) }

    context 'with frozen Hashes nested in Hashes and Arrays' do
      let(:value) { Grape::Util::DeepFreeze.deep_freeze('a' => [[{ 'b' => [] }], 'c'], 'd' => { 'e' => {} }) }

      it { is_expected.to eq(value) }

      it 'answers containers that can be written into' do
        copy['a'][0][0]['b'] << 1
        copy['d']['e'][:f] = 2
        expect(copy).to eq('a' => [[{ 'b' => [1] }], 'c'], 'd' => { 'e' => { f: 2 } })
      end

      it 'leaves the value it was given as it was' do
        copy['a'] << 'x'
        expect(value).to eq('a' => [[{ 'b' => [] }], 'c'], 'd' => { 'e' => {} })
      end
    end

    context 'with a leaf' do
      let(:value) { { 'name' => +'leaf' } }

      it 'shares it' do
        expect(copy['name']).to equal(value['name'])
      end
    end

    context 'with neither a Hash nor an Array' do
      let(:value) { 'a' }

      it { is_expected.to equal(value) }
    end
  end
end
