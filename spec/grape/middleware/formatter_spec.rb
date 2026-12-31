# frozen_string_literal: true

describe Grape::Middleware::Formatter do
  subject { described_class.new(app) }

  let(:body) { { 'foo' => 'bar' } }
  let(:app) { ->(_env) { [200, {}, [body]] } }

  # What the formatter negotiates is recorded in the env it was handed.
  def format_negotiated(env)
    subject.call(env)
    env[Grape::Env::API_FORMAT]
  end

  context 'serialization' do
    let(:body) { { 'abc' => 'def' } }
    let(:env) do
      { Rack::PATH_INFO => '/somewhere', 'HTTP_ACCEPT' => 'application/json' }
    end

    it 'looks at the bodies for possibly serializable data' do
      r = Rack::MockResponse[*subject.call(env)]
      expect(r.body).to eq(body.to_json)
    end

    context 'default format' do
      subject { described_class.new(app, default_format: :json) }

      let(:body) { ['foo'] }
      let(:env) do
        { Rack::PATH_INFO => '/somewhere', 'HTTP_ACCEPT' => '*/*' }
      end

      it 'returns JSON' do
        body.instance_eval do
          def to_json(*_args)
            '"bar"'
          end
        end
        r = Rack::MockResponse[*subject.call(env)]
        expect(r.body).to eq('"bar"')
      end
    end

    context 'xml' do
      subject { described_class.new(app, content_types: { xml: 'application/xml' }) }

      let(:body) { +'string' }
      let(:env) do
        { Rack::PATH_INFO => '/somewhere.xml', 'HTTP_ACCEPT' => 'application/json' }
      end

      it 'calls #to_xml if the content type is xml' do
        body.instance_eval do
          def to_xml
            '<bar/>'
          end
        end
        r = Rack::MockResponse[*subject.call(env)]
        expect(r.body).to eq('<bar/>')
      end
    end
  end

  context 'error handling' do
    let(:formatter) { instance_double(Proc) }
    let(:env) do
      { Rack::PATH_INFO => '/somewhere.xml', 'HTTP_ACCEPT' => 'application/json' }
    end

    before do
      allow(Grape::Formatter).to receive(:formatter_for) { formatter }
    end

    it 'rescues formatter-specific exceptions' do
      allow(formatter).to receive(:call) { raise Grape::Exceptions::InvalidFormatter.new(String, 'xml') }

      expect do
        catch(:error) { subject.call(env) }
      end.not_to raise_error
    end

    it 'does not rescue other exceptions' do
      allow(formatter).to receive(:call) { raise StandardError }

      expect do
        catch(:error) { subject.call(Rack::PATH_INFO => '/somewhere.xml', 'HTTP_ACCEPT' => 'application/json') }
      end.to raise_error(StandardError).and output(/caught error of type StandardError in after callback/).to_stderr
    end

    # Under rescue_from :all the error becomes a 500 that nothing logs.
    it 'reports an exception it lets through' do
      allow(formatter).to receive(:call) { raise StandardError, 'boom' }

      expect do
        catch(:error) { subject.call(env) }
      rescue StandardError
        nil
      end.to output(/caught error of type StandardError in after callback inside Grape::Middleware::Formatter : boom/).to_stderr
    end
  end

  # #call only unwraps what #call! answers, so a caller that goes through
  # #call! gets the same formatted response.
  context 'when called through #call!' do
    it 'negotiates the format and formats the body' do
      env = { Rack::PATH_INFO => '/info.json' }
      _, headers, bodies = subject.call!(env)

      expect(env[Grape::Env::API_FORMAT]).to eq(:json)
      expect(headers[Rack::CONTENT_TYPE]).to eq('application/json')
      expect(bodies).to eq([body.to_json])
    end
  end

  # One instance answers every request, so it holds no request to hand out.
  it 'does not expose the per-request readers it inherits' do
    expect(subject).not_to respond_to(:env, :context, :rack_request, :query_params, :response)
  end

  # Run on its own, in front of an app that answers nothing, it still
  # negotiates the format for the request.
  context 'when the app answers nothing' do
    let(:app) { ->(_env) {} }

    it 'negotiates the format and answers an empty response' do
      env = { Rack::PATH_INFO => '/info', 'HTTP_ACCEPT' => 'application/json' }

      expect(subject.call(env)).to eq([])
      expect(env[Grape::Env::API_FORMAT]).to eq(:json)
    end
  end

  context 'detection' do
    context 'when path contains invalid byte sequence' do
      it 'does not raise an exception' do
        expect { subject.call(Rack::PATH_INFO => "/info.\x80") }.not_to raise_error
      end
    end

    it 'does not use the xml extension unless XML is declared' do
      expect(format_negotiated(Rack::PATH_INFO => '/info.xml')).to eq(:txt)
    end

    context 'when XML is declared' do
      subject { described_class.new(app, content_types: { xml: 'application/xml', txt: 'text/plain' }) }

      it 'uses the xml extension if one is provided' do
        expect(format_negotiated(Rack::PATH_INFO => '/info.xml')).to eq(:xml)
      end
    end

    it 'uses the json extension if one is provided' do
      expect(format_negotiated(Rack::PATH_INFO => '/info.json')).to eq(:json)
    end

    it 'uses the format parameter if one is provided' do
      expect(format_negotiated(Rack::PATH_INFO => '/info', Rack::QUERY_STRING => 'format=json')).to eq(:json)
    end

    # The query string is only parsed when it could name the format param, and
    # a percent-escaped key is what unescaping turns back into that name.
    it 'uses the format parameter when its name is percent-escaped' do
      expect(format_negotiated(Rack::PATH_INFO => '/info', Rack::QUERY_STRING => '%66ormat=json')).to eq(:json)
    end

    it 'uses the default format when the query string names no format' do
      expect(format_negotiated(Rack::PATH_INFO => '/info', Rack::QUERY_STRING => 'formats[]=json&informat=xml&a=format')).to eq(:txt)
    end

    it 'uses the default format if none is provided' do
      expect(format_negotiated(Rack::PATH_INFO => '/info')).to eq(:txt)
    end

    it 'uses the requested format if provided in headers' do
      expect(format_negotiated(Rack::PATH_INFO => '/info', 'HTTP_ACCEPT' => 'application/json')).to eq(:json)
    end

    it 'uses the file extension format if provided before headers' do
      expect(format_negotiated(Rack::PATH_INFO => '/info.txt', 'HTTP_ACCEPT' => 'application/json')).to eq(:txt)
    end
  end

  # The query string is Rack's to parse, and it is parsed when someone asks for
  # the params -- not to look for a format param that cannot be there.
  context 'when the query string is one Rack would refuse to parse' do
    let(:app) do
      Class.new(Grape::API) do
        format :json
        get('/reads') { { n: params.size } }
        get('/ignores') { { ok: true } }
      end
    end

    def get_with_query(path, query)
      env = Rack::MockRequest.env_for(path)
      env[Rack::QUERY_STRING] = query
      app.call(env)
    end

    it 'answers an endpoint that reads the params with 400' do
      status, = get_with_query('/reads', "foo#{'[a]' * Rack::Utils.param_depth_limit}=bar")
      expect(status).to eq(400)
    end

    it 'answers an endpoint that does not read them as it would any other request' do
      status, = get_with_query('/ignores', "foo#{'[a]' * Rack::Utils.param_depth_limit}=bar")
      expect(status).to eq(200)
    end

    it 'answers 400 when the query string could name the format' do
      status, = get_with_query('/ignores', "format#{'[a]' * Rack::Utils.param_depth_limit}=json")
      expect(status).to eq(400)
    end
  end

  context 'accept header detection' do
    subject { described_class.new(app, content_types: { xml: 'application/xml', json: 'application/json', txt: 'text/plain' }) }

    context 'when header contains invalid byte sequence' do
      it 'does not raise an exception' do
        expect { subject.call(Rack::PATH_INFO => '/info', 'HTTP_ACCEPT' => "Hello \x80") }.not_to raise_error
      end
    end

    it 'detects from the Accept header' do
      expect(format_negotiated(Rack::PATH_INFO => '/info', 'HTTP_ACCEPT' => 'application/xml')).to eq(:xml)
    end

    it 'uses quality rankings to determine formats' do
      expect(format_negotiated(Rack::PATH_INFO => '/info', 'HTTP_ACCEPT' => 'application/json; q=0.3,application/xml; q=1.0')).to eq(:xml)

      expect(format_negotiated(Rack::PATH_INFO => '/info', 'HTTP_ACCEPT' => 'application/json; q=1.0,application/xml; q=0.3')).to eq(:json)
    end

    it 'handles quality rankings mixed with nothing' do
      expect(format_negotiated(Rack::PATH_INFO => '/info', 'HTTP_ACCEPT' => 'application/json,application/xml; q=1.0')).to eq(:xml)

      expect(format_negotiated(Rack::PATH_INFO => '/info', 'HTTP_ACCEPT' => 'application/xml; q=1.0,application/json')).to eq(:json)
    end

    it 'handles quality rankings that have a default 1.0 value' do
      expect(format_negotiated(Rack::PATH_INFO => '/info', 'HTTP_ACCEPT' => 'application/json,application/xml;q=0.5')).to eq(:json)
      expect(format_negotiated(Rack::PATH_INFO => '/info', 'HTTP_ACCEPT' => 'application/xml;q=0.5,application/json')).to eq(:json)
    end

    it 'parses headers with other attributes' do
      expect(format_negotiated(Rack::PATH_INFO => '/info', 'HTTP_ACCEPT' => 'application/json; abc=2.3; q=1.0,application/xml; q=0.7')).to eq(:json)
    end

    it 'ensures that a quality of 0 is less preferred than any other content type' do
      expect(format_negotiated(Rack::PATH_INFO => '/info', 'HTTP_ACCEPT' => 'application/json;q=0.0,application/xml')).to eq(:xml)
      expect(format_negotiated(Rack::PATH_INFO => '/info', 'HTTP_ACCEPT' => 'application/xml,application/json;q=0.0')).to eq(:xml)
    end

    context 'with custom vendored content types' do
      context 'when registered' do
        subject { described_class.new(app, content_types: { custom: 'application/vnd.test+json' }) }

        # A format with no formatter of its own answers a String as it is.
        let(:body) { 'custom body' }

        it 'uses the custom type' do
          expect(format_negotiated(Rack::PATH_INFO => '/info', 'HTTP_ACCEPT' => 'application/vnd.test+json')).to eq(:custom)
        end
      end

      context 'when unregistered' do
        it 'returns the default content type text/plain' do
          r = Rack::MockResponse[*subject.call(Rack::PATH_INFO => '/info', 'HTTP_ACCEPT' => 'application/vnd.test+json')]
          expect(r.headers[Rack::CONTENT_TYPE]).to eq('text/plain')
        end
      end
    end

    it 'parses headers with symbols as hash keys' do
      env = { Rack::PATH_INFO => '/info', 'HTTP_ACCEPT' => 'application/xml', system_time: '091293' }
      subject.call(env)
      expect(env[:system_time]).to eq('091293')
    end

    # The answers to the lists common HTTP clients send are worked out when
    # the formatter is built, and are the ones a request would negotiate.
    described_class::COMMON_ACCEPT_HEADERS.each do |accept|
      context "with the common header #{accept}" do
        subject { described_class.new(app, content_types:) }

        let(:content_types) { { txt: 'text/plain', json: 'application/json', xml: 'application/xml' } }
        let(:negotiated) { described_class.format_for_accept(accept, content_types.invert) }

        it 'answers what matching it against the media types does' do
          expect(format_negotiated(Rack::PATH_INFO => '/info', 'HTTP_ACCEPT' => accept)).to eq(negotiated)
        end

        it 'does not match it against the media types again' do
          subject
          expect(Rack::Utils).not_to receive(:best_q_match)

          format_negotiated(Rack::PATH_INFO => '/info', 'HTTP_ACCEPT' => accept)
        end

        context 'when the media types are declared in another order' do
          let(:content_types) { { xml: 'application/xml', json: 'application/json', txt: 'text/plain' } }

          it 'answers what matching it against them in that order does' do
            expect(format_negotiated(Rack::PATH_INFO => '/info', 'HTTP_ACCEPT' => accept)).to eq(negotiated)
          end
        end
      end
    end
  end

  context 'content-type' do
    # A format with no formatter of its own answers a String as it is.
    let(:string_app) { ->(_env) { [200, {}, ['custom body']] } }

    it 'is set for json' do
      _, headers, = subject.call(Rack::PATH_INFO => '/info.json')
      expect(headers[Rack::CONTENT_TYPE]).to eq('application/json')
    end

    it 'is set for xml when XML is declared' do
      _, headers, = described_class.new(app, content_types: { xml: 'application/xml' }).call(Rack::PATH_INFO => '/info.xml')
      expect(headers[Rack::CONTENT_TYPE]).to eq('application/xml')
    end

    it 'is set for txt' do
      _, headers, = subject.call(Rack::PATH_INFO => '/info.txt')
      expect(headers[Rack::CONTENT_TYPE]).to eq('text/plain')
    end

    it 'is set for custom' do
      s = described_class.new(string_app, content_types: { custom: 'application/x-custom' })
      _, headers, = s.call(Rack::PATH_INFO => '/info.custom')
      expect(headers[Rack::CONTENT_TYPE]).to eq('application/x-custom')
    end

    it 'is set for vendored with registered type' do
      s = described_class.new(string_app, content_types: { custom: 'application/vnd.test+json' })
      _, headers, = s.call(Rack::PATH_INFO => '/info', 'HTTP_ACCEPT' => 'application/vnd.test+json')
      expect(headers[Rack::CONTENT_TYPE]).to eq('application/vnd.test+json')
    end
  end

  context 'format' do
    it 'uses custom formatter' do
      s = described_class.new(app, content_types: { custom: "don't care" }, formatters: { custom: ->(_obj, _env) { 'CUSTOM FORMAT' } })
      r = Rack::MockResponse[*s.call(Rack::PATH_INFO => '/info.custom')]
      expect(r.body).to eq('CUSTOM FORMAT')
    end

    context 'default' do
      let(:body) { ['blah'] }

      it 'uses default json formatter' do
        r = Rack::MockResponse[*subject.call(Rack::PATH_INFO => '/info.json')]
        expect(r.body).to eq(body.to_json)
      end
    end

    it 'uses custom json formatter' do
      s = described_class.new(app, formatters: { json: ->(_obj, _env) { 'CUSTOM JSON FORMAT' } })
      r = Rack::MockResponse[*s.call(Rack::PATH_INFO => '/info.json')]
      expect(r.body).to eq('CUSTOM JSON FORMAT')
    end
  end

  context 'no content responses' do
    let(:no_content_response) { ->(status) { [status, {}, []] } }

    Rack::Utils::STATUS_WITH_NO_ENTITY_BODY.each_key do |status|
      it "does not modify a #{status} response" do
        expected_response = no_content_response[status]
        allow(app).to receive(:call).and_return(expected_response)
        expect(subject.call({})).to eq(expected_response)
      end
    end
  end

  context 'input' do
    content_types = ['application/json', 'application/json; charset=utf-8'].freeze
    %w[POST PATCH PUT DELETE QUERY].each do |method|
      context 'when body is not nil or empty' do
        context 'when Content-Type is supported' do
          let(:io) { StringIO.new('{"is_boolean":true,"string":"thing"}') }
          let(:content_type) { 'application/json' }

          it "parses the body from #{method} and copies values into rack.request.form_hash" do
            env = {
              Rack::PATH_INFO => '/info',
              Rack::REQUEST_METHOD => method,
              'CONTENT_TYPE' => content_type,
              Rack::RACK_INPUT => io,
              'CONTENT_LENGTH' => io.length.to_s
            }
            subject.call(env)
            expect(env[Rack::RACK_REQUEST_FORM_HASH]['is_boolean']).to be true
            expect(env[Rack::RACK_REQUEST_FORM_HASH]['string']).to eq('thing')
          end

          it "merges into a pre-existing rack.request.form_hash when parsing the body from #{method}" do
            env = {
              Rack::PATH_INFO => '/info',
              Rack::REQUEST_METHOD => method,
              'CONTENT_TYPE' => content_type,
              Rack::RACK_INPUT => io,
              'CONTENT_LENGTH' => io.length.to_s,
              Rack::RACK_REQUEST_FORM_HASH => { 'existing' => 'value' }
            }
            subject.call(env)
            expect(env[Rack::RACK_REQUEST_FORM_HASH]['existing']).to eq('value')
            expect(env[Rack::RACK_REQUEST_FORM_HASH]['is_boolean']).to be true
            expect(env[Rack::RACK_REQUEST_FORM_HASH]['string']).to eq('thing')
          end
        end

        context 'when Content-Type is not supported' do
          let(:io) { StringIO.new('{"is_boolean":true,"string":"thing"}') }
          let(:content_type) { 'application/atom+xml' }

          it 'returns a 415 HTTP error status' do
            error = catch(:error) do
              subject.call(
                Rack::PATH_INFO => '/info',
                Rack::REQUEST_METHOD => method,
                'CONTENT_TYPE' => content_type,
                Rack::RACK_INPUT => io,
                'CONTENT_LENGTH' => io.length.to_s
              )
            end
            expect(error.status).to eq(415)
            expect(error.message).to eq("The provided content-type 'application/atom+xml' is not supported.")
          end
        end
      end

      context 'when body is nil' do
        let(:io) { instance_double(StringIO) }

        it 'does not read and parse the body' do
          expect(io).not_to receive(:read)
          subject.call(
            Rack::PATH_INFO => '/info',
            Rack::REQUEST_METHOD => method,
            'CONTENT_TYPE' => 'application/json',
            Rack::RACK_INPUT => io,
            'CONTENT_LENGTH' => '0'
          )
        end
      end

      context 'when body is empty' do
        let(:io) { instance_double(StringIO) }

        it 'does not read and parse the body' do
          expect(io).not_to receive(:read)
          subject.call(
            Rack::PATH_INFO => '/info',
            Rack::REQUEST_METHOD => method,
            'CONTENT_TYPE' => 'application/json',
            Rack::RACK_INPUT => io,
            'CONTENT_LENGTH' => 0
          )
        end
      end

      content_types.each do |content_type|
        context content_type do
          it "parses the body from #{method} and copies values into rack.request.form_hash" do
            io = StringIO.new('{"is_boolean":true,"string":"thing"}')
            env = {
              Rack::PATH_INFO => '/info',
              Rack::REQUEST_METHOD => method,
              'CONTENT_TYPE' => content_type,
              Rack::RACK_INPUT => io,
              'CONTENT_LENGTH' => io.length.to_s
            }
            subject.call(env)
            expect(env[Rack::RACK_REQUEST_FORM_HASH]['is_boolean']).to be true
            expect(env[Rack::RACK_REQUEST_FORM_HASH]['string']).to eq('thing')
          end
        end
      end
      it "parses the chunked body from #{method} and copies values into rack.request.from_hash" do
        io = StringIO.new('{"is_boolean":true,"string":"thing"}')
        env = {
          Rack::PATH_INFO => '/infol',
          Rack::REQUEST_METHOD => method,
          'CONTENT_TYPE' => 'application/json',
          Rack::RACK_INPUT => io,
          'HTTP_TRANSFER_ENCODING' => 'chunked'
        }
        subject.call(env)
        expect(env[Rack::RACK_REQUEST_FORM_HASH]['is_boolean']).to be true
        expect(env[Rack::RACK_REQUEST_FORM_HASH]['string']).to eq('thing')
      end

      it 'rewinds IO' do
        io = StringIO.new('{"is_boolean":true,"string":"thing"}')
        io.read
        env = {
          Rack::PATH_INFO => '/infol',
          Rack::REQUEST_METHOD => method,
          'CONTENT_TYPE' => 'application/json',
          Rack::RACK_INPUT => io,
          'HTTP_TRANSFER_ENCODING' => 'chunked'
        }
        subject.call(env)
        expect(env[Rack::RACK_REQUEST_FORM_HASH]['is_boolean']).to be true
        expect(env[Rack::RACK_REQUEST_FORM_HASH]['string']).to eq('thing')
      end

      it "parses the body from an xml #{method} and copies values into rack.request.from_hash" do
        io = StringIO.new('<thing><name>Test</name></thing>')
        env = {
          Rack::PATH_INFO => '/info.xml',
          Rack::REQUEST_METHOD => method,
          'CONTENT_TYPE' => 'application/xml',
          Rack::RACK_INPUT => io,
          'CONTENT_LENGTH' => io.length.to_s
        }
        described_class.new(app, content_types: { xml: 'application/xml' }).call(env)
        if Object.const_defined? :MultiXml
          expect(env[Rack::RACK_REQUEST_FORM_HASH]['thing']['name']).to eq('Test')
        else
          expect(env[Rack::RACK_REQUEST_FORM_HASH]['thing']['name']['__content__']).to eq('Test')
        end
      end

      [Rack::Request::FORM_DATA_MEDIA_TYPES, Rack::Request::PARSEABLE_DATA_MEDIA_TYPES].flatten.each do |content_type|
        it "ignores #{content_type}" do
          io = StringIO.new('name=Other+Test+Thing')
          env = {
            Rack::PATH_INFO => '/info',
            Rack::REQUEST_METHOD => method,
            'CONTENT_TYPE' => content_type,
            Rack::RACK_INPUT => io,
            'CONTENT_LENGTH' => io.length.to_s
          }
          subject.call(env)
          expect(env[Rack::RACK_REQUEST_FORM_HASH]).to be_nil
        end
      end
    end

    # RFC 10008, Sections 2 and 2.1: a QUERY carries the query in its content,
    # so a body that never says what it is cannot be read as the default format.
    context 'when a body is sent without a Content-Type' do
      def error_from(method)
        io = StringIO.new('{"is_boolean":true,"string":"thing"}')
        catch(:error) do
          subject.call(
            Rack::PATH_INFO => '/info',
            Rack::REQUEST_METHOD => method,
            Rack::RACK_INPUT => io,
            'CONTENT_LENGTH' => io.length.to_s
          )
          nil
        end
      end

      it 'rejects a QUERY with a 400 HTTP error status' do
        error = error_from(Grape::QUERY)

        expect(error.status).to eq(400)
        expect(error.message).to eq('The QUERY method requires a content-type.')
      end

      it 'leaves the default-format fallback in place for the other methods' do
        expect(%w[POST PATCH PUT DELETE].map { |method| error_from(method) }).to all(be_nil)
      end
    end

    # The headers say a body follows, but there is nothing to parse.
    context 'when a body is announced but not carried' do
      let(:env) { { Rack::PATH_INFO => '/info', Rack::REQUEST_METHOD => 'POST', 'CONTENT_TYPE' => 'application/json' } }

      def error_from(announced)
        catch(:error) do
          subject.call(env.merge!(announced))
          nil
        end
      end

      # Rack 3.1 made rack.input optional.
      it 'passes a request with no rack.input through unparsed' do
        expect(error_from('CONTENT_LENGTH' => '10')).to be_nil
        expect(env[Rack::RACK_REQUEST_FORM_HASH]).to be_nil
      end

      it 'passes a chunked request with an empty input through unparsed' do
        expect(error_from(Rack::RACK_INPUT => StringIO.new, 'HTTP_TRANSFER_ENCODING' => 'chunked')).to be_nil
        expect(env[Rack::RACK_REQUEST_FORM_HASH]).to be_nil
      end
    end
  end

  context 'send file' do
    let(:file) { instance_double(File) }
    let(:file_body) { Grape::ServeStream::StreamResponse.new(file) }
    let(:app) { ->(_env) { [200, {}, file_body] } }
    let(:body) { 'data' }
    let(:env) do
      { Rack::PATH_INFO => '/somewhere', 'HTTP_ACCEPT' => 'application/json' }
    end
    let(:headers) { { Rack::CONTENT_TYPE => 'application/json' } }

    it 'returns a file response' do
      allow(file).to receive(:each).and_yield(body)
      r = Rack::MockResponse[*subject.call(env)]
      expect(r).to be_successful
      expect(r.headers).to eq(headers)
      expect(r.body).to eq('data')
    end
  end

  context 'inheritable formatters' do
    subject { described_class.new(app, formatters: { invalid: invalid_formatter }, content_types: { invalid: 'application/x-invalid' }) }

    let(:invalid_formatter) do
      Class.new do
        def self.call(_, _)
          { message: 'invalid' }.to_json
        end
      end
    end

    let(:app) { ->(_env) { [200, {}, ['']] } }
    let(:env) do
      Rack::MockRequest.env_for('/hello.invalid', 'HTTP_ACCEPT' => 'application/x-invalid')
    end

    it 'returns response by invalid formatter' do
      r = Rack::MockResponse[*subject.call(env)]
      expect(JSON.parse(r.body)).to eq('message' => 'invalid')
    end
  end

  context 'custom parser raises exception and rescue options are enabled for backtrace and original_exception' do
    it 'adds the backtrace and original_exception to the error output' do
      subject = described_class.new(
        app,
        parsers: { json: ->(_object, _env) { raise StandardError, 'fail' } }
      )
      io = StringIO.new('{invalid}')
      error = catch(:error) do
        subject.call(
          Rack::PATH_INFO => '/info',
          Rack::REQUEST_METHOD => Rack::POST,
          'CONTENT_TYPE' => 'application/json',
          Rack::RACK_INPUT => io,
          'CONTENT_LENGTH' => io.length.to_s
        )
      end

      expect(error.message).to eq 'fail'
      expect(error.backtrace.size).to be >= 1
      expect(error.original_exception.class).to eq StandardError
    end
  end

  # Only a parser's StandardErrors are answered with a 400. Anything else --
  # an Interrupt, a SystemExit -- is not the body's fault and keeps going.
  context 'custom parser raises an exception that is not a StandardError' do
    it 'lets it through rather than answering 400' do
      subject = described_class.new(
        app,
        parsers: { json: ->(_object, _env) { raise NotImplementedError, 'fatal' } }
      )
      io = StringIO.new('{}')
      expect do
        catch(:error) do
          subject.call(
            Rack::PATH_INFO => '/info',
            Rack::REQUEST_METHOD => Rack::POST,
            'CONTENT_TYPE' => 'application/json',
            Rack::RACK_INPUT => io,
            'CONTENT_LENGTH' => io.length.to_s
          )
        end
      end.to raise_error(NotImplementedError, 'fatal')
    end
  end
end
