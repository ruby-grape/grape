# frozen_string_literal: true

describe Grape::Parser::Xml do
  describe '.call' do
    it 'answers 415 when the XML backend cannot be loaded' do
      allow(Grape::Xml).to receive(:parse).and_raise(LoadError, 'cannot load such file -- rexml/document')

      expect { described_class.call('<a>1</a>', {}) }.to raise_error(Grape::Exceptions::UnsupportedMediaType) do |error|
        expect(error.status).to eq(415)
        expect(error.message).to eq("The provided content-type 'application/xml' is not supported.")
      end
    end
  end
end
