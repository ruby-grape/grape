# frozen_string_literal: true

describe Grape::API::RelativePath do
  let(:app) do
    Class.new(Grape::API) do
      default_format :json

      params do
        optional :path, type: Grape::API::RelativePath
      end
      get do
      end

      params do
        optional :path, type: Grape::API::RelativePath
      end
      get :echo do
        { path: params[:path] }
      end

      params do
        optional :paths, type: Array[Grape::API::RelativePath]
      end
      get :list do
        { paths: params[:paths] }
      end

      params do
        optional :paths, type: Set[Grape::API::RelativePath]
      end
      get :set do
        { paths: params[:paths].to_a }
      end

      params do
        optional :path, type: Grape::API::RelativePath
      end
      post do
      end

      params do
        requires :name, type: Grape::API::RelativePath
      end
      get 'files/*name' do
      end

      params do
        optional :path, type: Grape::API::RelativePath, allow_blank: false
      end
      get :not_blank do
      end

      params do
        optional :path, type: Grape::API::RelativePath, coerce_with: ->(value) { value.delete_prefix('uploads/') }
      end
      get :coerce_with do
        { path: params[:path] }
      end
    end
  end

  [
    'report.pdf',
    'docs/report.pdf',
    'docs/',
    'docs//report.pdf',
    '.hidden',
    '..hidden',
    'report..pdf',
    '...',
    'café.pdf',
    '100%.pdf',
    'annual%20report.pdf',
    '%2e%2ehidden',
    'report%FF.pdf'
  ].each do |path|
    it "accepts #{path.inspect}" do
      get('/', path:)
      expect(last_response.status).to eq(200)
    end
  end

  {
    'an absolute path' => '/etc/passwd',
    'a path from a backslash' => '\\\\server\\share',
    'a parent directory' => '..',
    'the directory itself' => '.',
    'a leading .. segment' => '../secrets',
    'a .. segment in the middle' => 'docs/../../secrets',
    'a trailing .. segment' => 'docs/..',
    'a leading . segment' => './report.pdf',
    'a . segment in the middle' => 'docs/./report.pdf',
    'a .. segment after a backslash' => '..\\secrets',
    'backslash separators' => 'docs\\..\\..\\secrets',
    'a newline' => "report\n.pdf",
    'a NUL byte' => "report\0.pdf",
    'a tab' => "report\t.pdf",
    'a .. segment once decoded' => '%2e%2e%2fsecrets',
    'a .. segment decoded twice' => '%252e%252e%252fsecrets',
    'an encoded separator after ..' => '..%2fsecrets',
    'an encoded backslash after ..' => '..%5csecrets',
    'an absolute path once decoded' => '%2fetc%2fpasswd',
    'a NUL byte once decoded' => 'report%00.pdf'
  }.each do |description, path|
    it "refuses #{description}" do
      get('/', path:)
      expect(last_response.status).to eq(400)
      expect(last_response.body).to eq('{"error":"path is not a valid relative path"}')
    end
  end

  it 'leaves the path as it was sent' do
    get '/echo', path: 'annual%20report.pdf'
    expect(last_response.status).to eq(200)
    expect(last_response.body).to eq('{"path":"annual%20report.pdf"}')
  end

  it 'accepts null' do
    get '/', path: nil
    expect(last_response.status).to eq(200)
  end

  it 'accepts an empty path' do
    get '/', path: ''
    expect(last_response.status).to eq(200)
  end

  it 'refuses an empty path with allow_blank: false' do
    get '/not_blank', path: ''
    expect(last_response.status).to eq(400)
    expect(last_response.body).to eq('{"error":"path is empty"}')
  end

  describe 'a path holding an invalid byte' do
    it 'accepts one that stays inside' do
      get '/', path: "\xFFreport.pdf"
      expect(last_response.status).to eq(200)
    end

    it 'refuses one with a .. segment' do
      get '/', path: "\xFF/../secrets"
      expect(last_response.status).to eq(400)
    end

    it 'refuses one with a .. segment once decoded' do
      get '/', path: "\xFF%2f%2e%2e%2fsecrets"
      expect(last_response.status).to eq(400)
    end
  end

  describe 'an Array of paths' do
    it 'accepts paths that all stay inside' do
      get '/list', paths: ['report.pdf', 'docs/report.pdf']
      expect(last_response.status).to eq(200)
      expect(last_response.body).to eq('{"paths":["report.pdf","docs/report.pdf"]}')
    end

    it 'refuses one that does not' do
      get '/list', paths: ['report.pdf', '../secrets']
      expect(last_response.status).to eq(400)
      expect(last_response.body).to eq('{"error":"paths is not a valid relative path"}')
    end
  end

  describe 'a Set of paths' do
    it 'accepts paths that all stay inside' do
      get '/set', paths: ['report.pdf', 'report.pdf']
      expect(last_response.status).to eq(200)
      expect(last_response.body).to eq('{"paths":["report.pdf"]}')
    end

    it 'refuses one that does not' do
      get '/set', paths: ['report.pdf', '../secrets']
      expect(last_response.status).to eq(400)
      expect(last_response.body).to eq('{"error":"paths is not a valid relative path"}')
    end
  end

  describe 'a value that is not a String' do
    it 'refuses a Hash' do
      post '/', { path: { name: 'report.pdf' } }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response.status).to eq(400)
      expect(last_response.body).to eq('{"error":"path is not a valid relative path"}')
    end

    it 'refuses an Integer' do
      post '/', { path: 1 }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response.status).to eq(400)
      expect(last_response.body).to eq('{"error":"path is not a valid relative path"}')
    end
  end

  describe 'a route param' do
    it 'accepts a path that stays inside' do
      get '/files/docs/report'
      expect(last_response.status).to eq(200)
    end

    it 'refuses an encoded .. segment' do
      get '/files/..%2fsecrets'
      expect(last_response.status).to eq(400)
      expect(last_response.body).to eq('{"error":"name is not a valid relative path"}')
    end
  end

  describe 'with coerce_with' do
    it 'accepts what it returns when that stays inside' do
      get '/coerce_with', path: 'uploads/report.pdf'
      expect(last_response.status).to eq(200)
      expect(last_response.body).to eq('{"path":"report.pdf"}')
    end

    it 'refuses what it returns when that does not' do
      get '/coerce_with', path: 'uploads/../secrets'
      expect(last_response.status).to eq(400)
      expect(last_response.body).to eq('{"error":"path is invalid"}')
    end
  end
end
