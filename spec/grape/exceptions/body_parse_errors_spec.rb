# frozen_string_literal: true

describe Grape::Exceptions::ValidationErrors do
  # XML bodies are parsed only by an API that declares XML.
  let(:api_declaring_xml) do
    Class.new(Grape::API) do
      content_type :xml, 'application/xml'
      content_type :txt, 'text/plain'
    end
  end

  context 'api with rescue_from :all handler' do
    subject { Class.new(Grape::API) }

    before do
      subject.rescue_from :all do |_e|
        error! 'message was processed', 400
      end
      subject.params do
        requires :beer
      end
      subject.post '/beer' do
        'beer received'
      end
    end

    def app
      subject
    end

    context 'with content_type json' do
      it 'can recover from failed body parsing' do
        post '/beer', 'test', 'CONTENT_TYPE' => 'application/json'
        expect(last_response).to have_attributes(status: 400, body: 'message was processed')
      end
    end

    context 'with content_type xml' do
      subject { api_declaring_xml }

      it 'can recover from failed body parsing' do
        post '/beer', 'test', 'CONTENT_TYPE' => 'application/xml'
        expect(last_response).to have_attributes(status: 400, body: 'message was processed')
      end
    end

    context 'with content_type text' do
      it 'can recover from failed body parsing' do
        post '/beer', 'test', 'CONTENT_TYPE' => 'text/plain'
        expect(last_response).to have_attributes(status: 400, body: 'message was processed')
      end
    end

    context 'with no specific content_type' do
      it 'can recover from failed body parsing' do
        post '/beer', 'test', {}
        expect(last_response).to have_attributes(status: 400, body: 'message was processed')
      end
    end
  end

  context 'api with rescue_from :grape_exceptions handler' do
    subject { Class.new(Grape::API) }

    before do
      subject.rescue_from :all do |_e|
        error! 'message was processed', 400
      end
      subject.rescue_from :grape_exceptions

      subject.params do
        requires :beer
      end
      subject.post '/beer' do
        'beer received'
      end
    end

    def app
      subject
    end

    context 'with content_type json' do
      it 'returns body parsing error message' do
        post '/beer', 'test', 'CONTENT_TYPE' => 'application/json'
        expect(last_response).to have_attributes(status: 400, body: include('message body does not match declared format'))
      end
    end

    context 'with content_type xml' do
      subject { api_declaring_xml }

      it 'returns body parsing error message' do
        post '/beer', 'test', 'CONTENT_TYPE' => 'application/xml'
        expect(last_response).to have_attributes(status: 400, body: include('message body does not match declared format'))
      end
    end
  end

  context 'api with rescue_from :grape_exceptions handler with block' do
    subject { Class.new(Grape::API) }

    before do
      subject.rescue_from :grape_exceptions do |e|
        error! "Custom Error Contents, Original Message: #{e.message}", 400
      end

      subject.params do
        requires :beer
      end

      subject.post '/beer' do
        'beer received'
      end
    end

    def app
      subject
    end

    context 'with content_type json' do
      it 'returns body parsing error message' do
        post '/beer', 'test', 'CONTENT_TYPE' => 'application/json'
        expect(last_response).to have_attributes(status: 400, body: include('message body does not match declared format', 'Custom Error Contents, Original Message'))
      end
    end

    context 'with content_type xml' do
      subject { api_declaring_xml }

      it 'returns body parsing error message' do
        post '/beer', 'test', 'CONTENT_TYPE' => 'application/xml'
        expect(last_response).to have_attributes(status: 400, body: include('message body does not match declared format', 'Custom Error Contents, Original Message'))
      end
    end
  end

  context 'api without a rescue handler' do
    subject { Class.new(Grape::API) }

    before do
      subject.params do
        requires :beer
      end
      subject.post '/beer' do
        'beer received'
      end
    end

    def app
      subject
    end

    context 'and with content_type json' do
      it 'can recover from failed body parsing' do
        post '/beer', 'test', 'CONTENT_TYPE' => 'application/json'
        expect(last_response).to have_attributes(status: 400, body: include('message body does not match declared format', 'application/json'))
      end
    end

    context 'with content_type xml' do
      subject { api_declaring_xml }

      it 'can recover from failed body parsing' do
        post '/beer', 'test', 'CONTENT_TYPE' => 'application/xml'
        expect(last_response).to have_attributes(status: 400, body: include('message body does not match declared format', 'application/xml'))
      end
    end

    context 'with content_type text' do
      it 'can recover from failed body parsing' do
        post '/beer', 'test', 'CONTENT_TYPE' => 'text/plain'
        expect(last_response).to have_attributes(status: 400, body: 'beer is missing')
      end
    end

    context 'and with no specific content_type' do
      it 'can recover from failed body parsing' do
        post '/beer', 'test', {}
        # plain response with text/html
        expect(last_response).to have_attributes(status: 400, body: 'beer is missing')
      end
    end
  end
end
