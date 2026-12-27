# frozen_string_literal: true

describe Grape::DSL::Parameters do
  let(:app) do
    Class.new(Grape::API) do
      format :json
      build_with :hash

      helpers do
        params :range do
          optional :start_date, :end_date, type: Date
        end
      end

      params do
        optional :date, type: Date
        use :range
        exactly_one_of :date, %w[start_date end_date]
      end
      get(:dates) { declared(params, include_missing: false) }

      params do
        optional :widget_id, :gadget_id, :gadget_type
        mutually_exclusive :widget_id, %i[gadget_id gadget_type]
      end
      get :devices

      params do
        optional :start, :finish, :duration
        exactly_one_of %i[start finish], %i[duration start], message: { all_or_none: 'supply a complete interval' }
      end
      get :intervals

      params do
        requires :items, type: Array do
          optional :from, :to, :latitude, :longitude
          mutually_exclusive %i[from to], %i[latitude longitude], message: 'choose one location'
        end
      end
      post :locations
    end
  end

  let(:range) { { start_date: '2024-03-11', end_date: '2024-03-12' } }

  it 'counts the two fields from a reusable params block as one choice' do
    get '/dates', range
    expect(last_response).to have_attributes(status: 200, parse_json_body: range.stringify_keys)
  end

  it 'takes group names from the configuration of each mount' do
    api = Class.new(Grape::API) do
      format :json
      params do
        optional configuration[:date], configuration[:from], configuration[:to]
        exactly_one_of configuration[:date], [configuration[:from], configuration[:to]]
      end
      get :report
    end
    mounted = Class.new(Grape::API) { mount api, with: { date: :day, from: :first, to: :last } }
    session = Rack::Test::Session.new(mounted)

    session.get '/report', first: 1, last: 2
    expect(session.last_response).to have_attributes(status: 200)
    session.get '/report', first: 1
    expect(session.last_response).to have_attributes(status: 400, body: include('first, last provide all or none of parameters'))
  end

  it 'documents the individual query fields' do
    expect(app.routes.first.params.keys).to contain_exactly('date', 'start_date', 'end_date')
  end

  it 'names both ends of an incomplete range' do
    get '/dates', end_date: '2024-03-12'
    expect(last_response).to have_attributes(status: 400, body: include('start_date, end_date provide all or none of parameters'))
  end

  it 'names the individual fields when no choice was made' do
    get '/dates'
    expect(last_response).to have_attributes(status: 400, body: include('date, start_date, end_date are missing'))
  end

  it 'rejects a date alongside all or part of a range' do
    get '/dates', date: '2024-03-11', start_date: '2024-03-11'
    expect(last_response).to have_attributes(status: 400, body: include('date, start_date are mutually exclusive'))
    get '/dates', range.merge(date: '2024-03-11')
    expect(last_response).to have_attributes(status: 400, body: include('date, start_date, end_date are mutually exclusive'))
  end

  it 'allows no selection or one complete group with mutually_exclusive' do
    get '/devices'
    expect(last_response).to have_attributes(status: 200)
    get '/devices', gadget_id: '42', gadget_type: 'phone'
    expect(last_response).to have_attributes(status: 200)
    get '/devices', gadget_id: '42'
    expect(last_response).to have_attributes(status: 400, body: include('gadget_id, gadget_type provide all or none of parameters'))
  end

  it 'rejects a group alongside another choice with mutually_exclusive' do
    get '/devices', widget_id: '7', gadget_id: '42', gadget_type: 'phone'
    expect(last_response).to have_attributes(status: 400, body: include('widget_id, gadget_id, gadget_type are mutually exclusive'))
  end

  it 'checks the groups separately for each item and keeps the custom message' do
    point = { latitude: 1, longitude: 2 }
    line = { from: 'A', to: 'B' }
    post '/locations', { items: [point, line, line.merge(point)] }.to_json, 'CONTENT_TYPE' => 'application/json'
    expect(last_response).to have_attributes(status: 400, parse_json_body: { 'error' => 'items[2][from], items[2][to], items[2][latitude], items[2][longitude] choose one location' })
  end

  it 'recognizes a shared parameter in either position' do
    get '/intervals', start: 12, finish: 15
    expect(last_response).to have_attributes(status: 200)
    get '/intervals', duration: 3, start: 12
    expect(last_response).to have_attributes(status: 200)
  end

  it 'names only the supplied fields when several groups could be completed' do
    get '/intervals', start: 12
    expect(last_response).to have_attributes(status: 400, parse_json_body: { 'error' => 'start supply a complete interval' })
  end

  it 'uses the message for an incomplete group and defaults for other errors' do
    get '/intervals', duration: 3
    expect(last_response).to have_attributes(status: 400, body: include('start, duration supply a complete interval'))
    get '/intervals', start: 12, finish: 15, duration: 3
    expect(last_response).to have_attributes(status: 400, body: include('start, finish, duration are mutually exclusive'))
  end

  %i[exactly_one_of mutually_exclusive].each do |validator|
    it "leaves unset names out of a group passed to #{validator}" do
      api = Class.new(Grape::API) do
        format :json
        params do
          optional :date, :from, :to
          public_send(validator, :date, [configuration[:from], configuration[:to], configuration[:zone]])
        end
        get :report
      end
      mounted = Class.new(Grape::API) { mount api, with: { from: :from, to: :to } }
      session = Rack::Test::Session.new(mounted)

      session.get '/report', from: 1, to: 2
      expect(session.last_response).to have_attributes(status: 200)
      session.get '/report', from: 1
      expect(session.last_response).to have_attributes(status: 400, body: include('from, to provide all or none of parameters'))
    end

    it "rejects a single group passed to #{validator}" do
      expect do
        Class.new(Grape::API) do
          params do
            optional :beer, :wine
            public_send(validator, %i[beer wine])
          end
        end
      end.to raise_error(ArgumentError, /at least two distinct choices/)
    end
  end

  it 'still requires a choice when the entire range is unset' do
    api = Class.new(Grape::API) do
      format :json
      params do
        optional :date
        exactly_one_of :date, [configuration[:from], configuration[:to]]
      end
      get :report
    end
    mounted = Class.new(Grape::API) { mount api }
    session = Rack::Test::Session.new(mounted)

    session.get '/report'
    expect(session.last_response).to have_attributes(status: 400, body: include('date'))
    session.get '/report', date: 1
    expect(session.last_response).to have_attributes(status: 200)
  end

  it 'counts the same group in different orders as a single choice' do
    expect do
      Class.new(Grape::API) do
        params do
          optional :beer, :wine
          exactly_one_of %i[beer wine], %w[wine beer]
        end
      end
    end.to raise_error(ArgumentError, /at least two distinct choices/)
  end

  it 'rejects an empty group when defining the endpoint' do
    expect do
      Class.new(Grape::API) do
        params do
          exactly_one_of :date, []
        end
      end
    end.to raise_error(ArgumentError, /non-empty array/)
  end
end
