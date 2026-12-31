# frozen_string_literal: true

describe Grape::Util::WeakList do
  subject(:list) { described_class.new }

  let(:elements) { Array.new(3) { Object.new } }

  before { elements.each { |element| list << element } }

  it 'lists its elements in the order they were added' do
    expect([list.to_a, list.size, list.last]).to eq [elements, 3, elements.last]
  end

  it 'deletes an element' do
    list.delete(elements[1])

    expect(list.to_a).to eq elements.values_at(0, 2)
  end

  it 'lets go of an element nothing else holds', if: RUBY_ENGINE == 'ruby' do
    Thread.new { list << Object.new }.join
    GC.start

    expect(list.to_a).to eq elements
  end
end
