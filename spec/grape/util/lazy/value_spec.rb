# frozen_string_literal: true

describe Grape::Util::Lazy::Value do
  subject(:configuration) { Grape::Util::EndpointConfiguration.new(config) }

  describe 'comparing and negating' do
    let(:config) { { secure: true, db: { 'host' => %w[localhost] } } }
    let(:resolution) { 'Use `given configuration[:secure]`, or read it in a `mounted` block' }

    it 'raises on ==, whatever the configuration holds' do
      expect { configuration[:secure] == true }
        .to raise_error(Grape::Exceptions::UnevaluatedConfiguration, /configuration\[:secure\] has no value yet where it is read, so `==` cannot answer.*#{Regexp.escape(resolution)}/m)
    end

    it 'raises on !=' do
      expect { configuration[:secure] != true }.to raise_error(Grape::Exceptions::UnevaluatedConfiguration, /`!=` cannot answer/)
    end

    it 'raises on !' do
      expect { !configuration[:secure] }.to raise_error(Grape::Exceptions::UnevaluatedConfiguration, /`!` cannot answer/)
    end

    it 'raises on a key the configuration does not hold' do
      expect { configuration[:missing] == true }
        .to raise_error(Grape::Exceptions::UnevaluatedConfiguration, /configuration\[:missing\] has no value yet/)
    end

    it 'names a nested read' do
      expect { configuration[:db]['host'][0] == 'localhost' }
        .to raise_error(Grape::Exceptions::UnevaluatedConfiguration, /configuration\[:db\]\["host"\]\[0\] has no value yet/)
    end

    it 'names the configuration itself' do
      expect { configuration == {} }.to raise_error(Grape::Exceptions::UnevaluatedConfiguration, /\bconfiguration has no value yet/)
    end

    it 'leaves the evaluated value to compare' do
      expect(configuration[:secure].evaluate == true).to be true
    end
  end
end
