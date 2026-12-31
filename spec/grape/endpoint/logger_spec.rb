# frozen_string_literal: true

describe Grape::Endpoint, '#logger' do
  let(:log_output) { StringIO.new }
  let(:configured_logger) { Logger.new(log_output) }

  context 'inside a route handler' do
    let(:app) do
      logger_instance = configured_logger
      Class.new(Grape::API) do
        format :txt
        logger logger_instance
        get('/') do
          logger.error('from-route')
          'ok'
        end
      end
    end

    it "returns the API's configured logger" do
      get '/'
      expect(log_output.string).to include('from-route')
    end
  end

  context 'when another API sets a logger of its own' do
    let(:other_output) { StringIO.new }
    let(:app) do
      logger_instance = configured_logger
      other_logger = Logger.new(other_output)
      api = Class.new(Grape::API) do
        format :txt
        logger logger_instance
        get('/') do
          logger.error('from-route')
          'ok'
        end
      end
      Class.new(Grape::API) { logger other_logger }
      api
    end

    it "keeps returning this API's logger" do
      get '/'
      expect(log_output.string).to include('from-route')
      expect(other_output.string).to be_empty
    end
  end

  context 'inside an API mounted under one that sets a logger' do
    let(:app) do
      logger_instance = configured_logger
      mounted = Class.new(Grape::API) do
        format :txt
        get('/') do
          logger.error('from-mounted-route')
          'ok'
        end
      end
      Class.new(Grape::API) do
        logger logger_instance
        mount mounted
      end
    end

    it "returns the mounting API's logger" do
      get '/'
      expect(log_output.string).to include('from-mounted-route')
    end
  end

  context 'inside a mounted API that sets a logger of its own' do
    let(:mounted_output) { StringIO.new }
    let(:app) do
      logger_instance = configured_logger
      mounted_logger = Logger.new(mounted_output)
      mounted = Class.new(Grape::API) do
        format :txt
        logger mounted_logger
        get('/') do
          logger.error('from-mounted-route')
          'ok'
        end
      end
      Class.new(Grape::API) do
        logger logger_instance
        mount mounted
      end
    end

    it "returns the mounted API's logger" do
      get '/'
      expect(mounted_output.string).to include('from-mounted-route')
      expect(log_output.string).to be_empty
    end
  end

  context 'inside a before/after/after_validation/finally filter' do
    let(:app) do
      logger_instance = configured_logger
      Class.new(Grape::API) do
        format :txt
        logger logger_instance
        before              { logger.error('from-before') }

        before_validation   { logger.error('from-before_validation') }
        after_validation    { logger.error('from-after_validation') }
        after               { logger.error('from-after') }

        finally             { logger.error('from-finally') }
        get('/') { 'ok' }
      end
    end

    it 'is reachable in every filter' do
      get '/'
      log = log_output.string
      expect(log).to include('from-before')
      expect(log).to include('from-before_validation')
      expect(log).to include('from-after_validation')
      expect(log).to include('from-after')
      expect(log).to include('from-finally')
    end
  end

  context 'inside a rescue_from block' do
    let(:app) do
      logger_instance = configured_logger
      Class.new(Grape::API) do
        format :txt
        logger logger_instance
        rescue_from :all do |e|
          logger.error("rescued: #{e.class}")
          error!('handled', 500)
        end
        get('/') { raise ArgumentError, 'boom' }
      end
    end

    it 'is reachable from the handler' do
      get '/'
      expect(log_output.string).to include('rescued: ArgumentError')
    end
  end

  context 'when a user-defined helper overrides #logger' do
    let(:app) do
      logger_instance = configured_logger
      Class.new(Grape::API) do
        format :txt
        logger logger_instance
        helpers do
          def logger
            'overridden-helper'
          end
        end
        get('/') { logger }
      end
    end

    it 'honours the user override (helpers win over endpoint method)' do
      expect { get '/' }.to output(/helper method `logger` overrides Grape::Endpoint#logger/).to_stderr
      expect(last_response.body).to eq('overridden-helper')
    end
  end
end
