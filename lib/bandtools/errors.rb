# frozen_string_literal: true

module BandTools
  class Error < StandardError; end

  class APIError < Error
    attr_reader :api_message, :status_code, :response, :location, :retry_after

    def initialize(status_code, message, response = nil, location: nil, retry_after: nil)
      @api_message = message
      @status_code = status_code
      @response = response
      @location = location
      @retry_after = retry_after
      super(message)
    end

    def to_s
      "BandTools API error #{status_code}: #{api_message}"
    end

    def message
      api_message
    end

    def code
      response.dig('error', 'code') if response.is_a?(Hash) && response['error'].is_a?(Hash)
    end
  end

  class ConnectionError < Error; end
end
