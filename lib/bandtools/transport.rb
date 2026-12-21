# frozen_string_literal: true

require 'json'
require 'net/http'
require 'pathname'
require 'securerandom'
require 'timeout'
require 'uri'

require_relative 'errors'

module BandTools
  class Transport
    USER_AGENT = 'bandtools-api-ruby-example/0.1.0'
    MIME_TYPES = {
      '.csv' => 'text/csv',
      '.gif' => 'image/gif',
      '.jpeg' => 'image/jpeg',
      '.jpg' => 'image/jpeg',
      '.m4a' => 'audio/mp4',
      '.m4v' => 'video/mp4',
      '.mp3' => 'audio/mpeg',
      '.mp4' => 'video/mp4',
      '.mpeg' => 'video/mpeg',
      '.mpg' => 'video/mpeg',
      '.pdf' => 'application/pdf',
      '.png' => 'image/png',
      '.webp' => 'image/webp'
    }.freeze

    JSONResponse = Struct.new(:status_code, :location, :body, keyword_init: true)

    class FileUpload
      def initialize(field_name, path, content_type = nil, fields = [])
        @field_name = field_name
        @path = path
        @content_type = content_type
        @fields = fields
      end

      def multipart_body(boundary)
        file = Pathname.new(@path.to_s)
        type = @content_type || MIME_TYPES.fetch(file.extname.downcase, 'application/octet-stream')
        disposition = %(Content-Disposition: form-data; name="#{@field_name}")
        lines = [
          "--#{boundary}",
          %(#{disposition}; filename="#{file.basename}"),
          "Content-Type: #{type}",
          '',
          file.binread
        ]
        @fields.each do |name, value|
          lines.push("--#{boundary}", %(Content-Disposition: form-data; name="#{name}"), '', value)
        end
        lines.push("--#{boundary}--", '').map(&:b).join("\r\n")
      end
    end

    attr_reader :api_token, :base_url, :timeout, :upload_timeout
    attr_accessor :http_client

    def initialize(api_token:, base_url:, timeout:, upload_timeout: 120)
      raise ArgumentError, 'api_token is required' if api_token.to_s.empty?

      @api_token = api_token
      @base_url = base_url.delete_suffix('/')
      @timeout = timeout
      @upload_timeout = upload_timeout
      @http_client = Net::HTTP
    end

    def request_json(method, path, query: nil, json_body: nil, file_upload: nil, headers: nil)
      request_json_with_metadata(method, path, query:, json_body:, file_upload:, headers:).body
    end

    def request_json_with_metadata(method, path, query: nil, json_body: nil, file_upload: nil,
                                   upload: false, headers: nil)
      response = request(method, path, query:, json_body:, file_upload:, upload:, headers:)
      body = parse_response(response)
      raise APIError.new(0, 'Expected a JSON object response') unless body.is_a?(Hash)

      JSONResponse.new(status_code: response.code.to_i, location: response['Location'], body:)
    end

    def request_bytes(method, path, query: nil)
      response = request(method, path, query:)
      return response.body if response.code.to_i != 204 && !response.body.to_s.empty?

      raise APIError.new(0, 'Expected a binary response')
    end

    def request_redirect(path)
      uri = build_uri(path, nil)
      response = perform_request(uri, build_request('get', uri),
                                 request_timeout: timeout, allow_redirect: true)
      location = response['Location']
      return location if response.code.to_i == 302 && !location.to_s.empty?

      raise APIError.new(response.code.to_i, 'Expected a 302 redirect with a Location header')
    end

    def request_none(method, path, query: nil, json_body: nil, file_upload: nil)
      request(method, path, query:, json_body:, file_upload:)
      nil
    end

    private

    def request(method, path, query: nil, json_body: nil, file_upload: nil, upload: false,
                headers: nil)
      uri = build_uri(path, query)
      http_request = build_request(method, uri, json_body:, file_upload:, headers:)
      request_timeout = upload || file_upload ? upload_timeout : timeout
      perform_request(uri, http_request, request_timeout:)
    end

    def build_uri(path, query)
      uri = URI("#{base_url}#{path}")
      clean_query = query&.compact
      uri.query = URI.encode_www_form(clean_query) if clean_query&.any?
      uri
    end

    def build_request(method, uri, json_body: nil, file_upload: nil, headers: nil)
      http_request = Net::HTTP.const_get(method.capitalize).new(uri)
      default_headers = { 'Accept' => 'application/json', 'Authorization' => "Bearer #{api_token}",
                          'User-Agent' => USER_AGENT }
      (headers || {}).merge(default_headers).each { |name, value| http_request[name] = value }

      apply_json_body(http_request, json_body) unless json_body.nil?
      apply_file_upload(http_request, file_upload) unless file_upload.nil?
      http_request
    end

    def apply_json_body(http_request, json_body)
      http_request['Content-Type'] = 'application/json'
      http_request.body = JSON.generate(json_body)
    end

    def apply_file_upload(http_request, upload)
      boundary = "bandtools-#{SecureRandom.hex}"
      http_request['Content-Type'] = "multipart/form-data; boundary=#{boundary}"
      http_request.body = upload.multipart_body(boundary)
    end

    def perform_request(uri, http_request, request_timeout:, allow_redirect: false)
      http_client.start(uri.hostname, uri.port, use_ssl: uri.scheme == 'https') do |http|
        http.read_timeout = request_timeout
        http.open_timeout = request_timeout
        response = http.request(http_request)
        status = response.code.to_i
        unless status.between?(200, 299) || (allow_redirect && status == 302)
          raise_api_error(response)
        end

        response
      end
    rescue SocketError, SystemCallError, Timeout::Error => e
      raise ConnectionError, e.message
    end

    def parse_response(response)
      return if response.code.to_i == 204 || response.body.to_s.empty?

      content_type = response['Content-Type'].to_s
      return { 'data' => response.body } unless content_type.include?('application/json')

      JSON.parse(response.body)
    end

    def raise_api_error(response)
      parsed = parse_error_body(response.body)
      message = error_message(parsed) || response.message || 'Request failed'
      raise APIError.new(response.code.to_i, message, parsed,
                         location: response['Location'], retry_after: response['Retry-After'])
    end

    def parse_error_body(body)
      return nil if body.to_s.empty?

      JSON.parse(body)
    rescue JSON::ParserError
      body
    end

    def error_message(parsed)
      return parsed unless parsed.is_a?(Hash)

      error = parsed['error']
      return error['message'] || error['detail'] if error.is_a?(Hash)

      parsed['message']
    end
  end
end
