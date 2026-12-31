# frozen_string_literal: true

# A name read from +configuration+ is nil when the mount leaves it out.
describe Grape::DSL::Parameters do
  include Rack::Test::Methods

  let(:app) do
    declared_rule = rule
    api = Class.new(Grape::API) do
      format :json
      params do
        optional :beer, :wine, :juice
        public_send(declared_rule, configuration[:first], configuration[:second], configuration[:third])
      end
      get :drinks
    end
    Class.new(Grape::API) { mount api, with: { first: :beer, second: :wine } }
  end

  shared_examples 'a rule about the configured names' do
    it 'documents no param for the unset name' do
      expect(app.routes.first.params.keys).to contain_exactly('beer', 'wine', 'juice')
    end
  end

  describe '.all_or_none_of' do
    let(:rule) { :all_or_none_of }

    it_behaves_like 'a rule about the configured names'

    it 'accepts all the configured names' do
      get '/drinks', beer: 1, wine: 1
      expect(last_response).to have_attributes(status: 200)
    end

    it 'names only the configured ones when some are missing' do
      get '/drinks', beer: 1
      expect(last_response).to have_attributes(status: 400, parse_json_body: { 'error' => 'beer, wine provide all or none of parameters' })
    end
  end

  describe '.exactly_one_of' do
    let(:rule) { :exactly_one_of }

    it_behaves_like 'a rule about the configured names'

    it 'names only the configured ones when none is sent' do
      get '/drinks', juice: 1
      expect(last_response).to have_attributes(status: 400, parse_json_body: { 'error' => 'beer, wine are missing, exactly one parameter must be provided' })
    end
  end

  describe '.at_least_one_of' do
    let(:rule) { :at_least_one_of }

    it_behaves_like 'a rule about the configured names'

    it 'names only the configured ones when none is sent' do
      get '/drinks', juice: 1
      expect(last_response).to have_attributes(status: 400, parse_json_body: { 'error' => 'beer, wine are missing, at least one parameter must be provided' })
    end
  end

  describe '.mutually_exclusive' do
    let(:rule) { :mutually_exclusive }

    it_behaves_like 'a rule about the configured names'
  end
end
