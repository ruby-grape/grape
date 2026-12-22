# frozen_string_literal: true

describe Grape::Exceptions::ConfigureAfterInstanceMount do
  let(:error) { described_class.new('Admin', 'Middle', 'Root') }

  it 'names the three APIs, the problem and the ways out' do
    expect(error.message).to include('Root inherits Grape::API::Instance, which mounted Middle before the configuration of Admin was written')
      .and include('Write the configuration of Admin before Root mounts Middle, or inherit Root from Grape::API')
  end
end
