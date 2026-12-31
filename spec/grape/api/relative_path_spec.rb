# frozen_string_literal: true

describe Grape::API::RelativePath do
  let(:app) do
    Class.new(Grape::API) do
      default_format :json

      params do
        optional :path, type: Grape::API::RelativePath
      end
      get do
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
        { received: true }
      end

      params do
        requires :name, type: Grape::API::RelativePath
      end
      get 'files/*name' do
        { name: params[:name] }
      end

      params do
        optional :path, type: Grape::API::RelativePath, allow_blank: false
      end
      get :not_blank do
        { path: params[:path] }
      end

      params do
        optional :path, type: Grape::API::RelativePath, coerce_with: ->(value) { value.delete_prefix('uploads/') }
      end
      get :coerce_with do
        { path: params[:path] }
      end

      params do
        optional :paths, type: Array[Grape::API::RelativePath], coerce_with: ->(value) { value.split(',') }
      end
      get :split do
        { paths: params[:paths] }
      end

      params do
        optional :one, type: Grape::API::RelativePath, values: %w[a.pdf b.pdf]
        optional :other, type: Grape::API::RelativePath, except_values: %w[.htaccess]
      end
      get :values do
        params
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
    'caf%C3%A9.pdf',
    '%2e%2ehidden',
    'report.pdf~',
    'docs/~/report.pdf',
    'report:v2.pdf',
    'backup-2026-12-22T10:00:00.sql.gz',
    "annual%#{'25' * 4}20report.pdf"
  ].each do |path|
    it "accepts #{path.inspect} and leaves it as it was sent" do
      get('/', path:)
      expect(last_response).to have_attributes(status: 200, parse_json_body: { 'path' => path })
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
    'a NUL byte once decoded' => 'report%00.pdf',
    'the home directory' => '~',
    'a path under the home directory' => '~/.ssh/id_rsa',
    "a path under another user's home" => '~root/.ssh/id_rsa',
    'a path under the home directory once decoded' => '%7e/.ssh/id_rsa',
    'a URL' => 'http://evil.example/secrets',
    'a file URL' => 'file:///etc/passwd',
    'a URL once decoded' => 'http%3a%2f%2fevil.example%2fsecrets',
    'a drive letter' => 'C:/Windows/win.ini',
    'a drive letter before a backslash' => 'C:\\Windows\\win.ini',
    'a drive letter without a separator' => 'c:win.ini',
    'an overlong .. segment, which a lenient decoder reads' => "\xC0\xAE\xC0\xAE\xC0\xAFsecrets",
    'an overlong .. segment once decoded' => '%c0%ae%c0%ae%c0%afsecrets',
    'a .. segment around an invalid byte, which a lenient decoder drops' => ".\xFF./secrets",
    'an invalid byte once decoded' => 'report%FF.pdf',
    'a path still encoded after five more decodings' => "annual%#{'25' * 5}20report.pdf"
  }.each do |description, path|
    it "refuses #{description}" do
      get('/', path:)
      expect(last_response).to have_attributes(status: 400, parse_json_body: { 'error' => 'path is not a valid relative path' })
    end
  end

  it 'accepts null' do
    get '/', path: nil
    expect(last_response).to have_attributes(status: 200, parse_json_body: { 'path' => nil })
  end

  it 'accepts an empty path' do
    get '/', path: ''
    expect(last_response).to have_attributes(status: 200, parse_json_body: { 'path' => '' })
  end

  it 'refuses an empty path with allow_blank: false' do
    get '/not_blank', path: ''
    expect(last_response).to have_attributes(status: 400, parse_json_body: { 'error' => 'path is empty' })
  end

  # Any bytes are valid in ISO-8859-1.
  it 'refuses bytes that are not UTF-8 whatever encoding a multipart part declares' do
    part = "Content-Disposition: form-data; name=\"path\"\r\nContent-Type: text/plain; charset=ISO-8859-1"
    body = "--X\r\n#{part}\r\n\r\n".b + "\xC0\xAE\xC0\xAE\xC0\xAFsecrets".b + "\r\n--X--\r\n".b
    post '/', body, 'CONTENT_TYPE' => 'multipart/form-data; boundary=X'
    expect(last_response).to have_attributes(status: 400, parse_json_body: { 'error' => 'path is not a valid relative path' })
  end

  describe 'an Array of paths' do
    it 'accepts paths that all stay inside' do
      get '/list', paths: ['report.pdf', 'docs/report.pdf']
      expect(last_response).to have_attributes(status: 200, parse_json_body: { 'paths' => ['report.pdf', 'docs/report.pdf'] })
    end

    it 'refuses one that does not' do
      get '/list', paths: ['report.pdf', '../secrets']
      expect(last_response).to have_attributes(status: 400, parse_json_body: { 'error' => 'paths is not a valid relative path' })
    end
  end

  describe 'a Set of paths' do
    it 'accepts paths that all stay inside' do
      get '/set', paths: ['report.pdf', 'report.pdf']
      expect(last_response).to have_attributes(status: 200, parse_json_body: { 'paths' => ['report.pdf'] })
    end

    it 'refuses one that does not' do
      get '/set', paths: ['report.pdf', '../secrets']
      expect(last_response).to have_attributes(status: 400, parse_json_body: { 'error' => 'paths is not a valid relative path' })
    end
  end

  describe 'a value that is not a String' do
    it 'refuses a Hash' do
      post '/', { path: { name: 'report.pdf' } }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response).to have_attributes(status: 400, parse_json_body: { 'error' => 'path is not a valid relative path' })
    end

    it 'refuses an Integer' do
      post '/', { path: 1 }.to_json, 'CONTENT_TYPE' => 'application/json'
      expect(last_response).to have_attributes(status: 400, parse_json_body: { 'error' => 'path is not a valid relative path' })
    end
  end

  describe 'a route param' do
    it 'accepts a path that stays inside' do
      get '/files/docs/report'
      expect(last_response).to have_attributes(status: 200, parse_json_body: { 'name' => 'docs/report' })
    end

    it 'refuses an encoded .. segment' do
      get '/files/..%2fsecrets'
      expect(last_response).to have_attributes(status: 400, parse_json_body: { 'error' => 'name is not a valid relative path' })
    end
  end

  describe 'with coerce_with' do
    it 'accepts what it returns when that stays inside' do
      get '/coerce_with', path: 'uploads/report.pdf'
      expect(last_response).to have_attributes(status: 200, parse_json_body: { 'path' => 'report.pdf' })
    end

    it 'refuses what it returns when that does not' do
      get '/coerce_with', path: 'uploads/../secrets'
      expect(last_response).to have_attributes(status: 400, parse_json_body: { 'error' => 'path is invalid' })
    end

    it 'checks each path of an Array it returns' do
      get '/split', paths: 'report.pdf,docs/report.pdf'
      expect(last_response).to have_attributes(status: 200, parse_json_body: { 'paths' => ['report.pdf', 'docs/report.pdf'] })

      get '/split', paths: 'report.pdf,../secrets'
      expect(last_response).to have_attributes(status: 400, parse_json_body: { 'error' => 'paths is invalid' })
    end
  end

  describe 'with values or except_values' do
    it 'accepts a path they allow' do
      get '/values', one: 'a.pdf', other: 'docs/.htaccess'
      expect(last_response).to have_attributes(status: 200, parse_json_body: { 'one' => 'a.pdf', 'other' => 'docs/.htaccess' })
    end

    it 'refuses a path they do not, or that leaves the directory' do
      get '/values', one: 'c.pdf', other: '.htaccess'
      expect(last_response).to have_attributes(status: 400, parse_json_body: { 'error' => 'one does not have a valid value, other has a value not allowed' })

      get '/values', other: '../.htaccess'
      expect(last_response).to have_attributes(status: 400, parse_json_body: { 'error' => 'other is not a valid relative path' })
    end
  end
end
