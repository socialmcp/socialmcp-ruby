# frozen_string_literal: true

module SocialMCP
  # Every error this gem raises.
  class Error < StandardError; end

  # The API answered with an error. Branch on {#code}: it is stable (e.g. +too_long+,
  # +account_not_connected+).
  class APIError < Error
    # @return [Integer] the HTTP status
    attr_reader :status
    # @return [String] a stable error code, or "unknown" when the body wasn't the usual JSON
    attr_reader :code
    # @return [Hash{String => Object}, nil] more about the error, when the API gives it
    attr_reader :details
    # @return [Hash{String => String}] the response headers (lower-case names)
    attr_reader :headers

    def initialize(message = nil, status: nil, code: "unknown", details: nil, headers: {})
      super(message || "HTTP #{status}")
      @status = status
      @code = code
      @details = details
      @headers = headers
    end

    # @api private
    def self.from_response(status, body, headers)
      code = "unknown"
      message = body.to_s.empty? ? "HTTP #{status}" : body.to_s
      details = nil
      begin
        err = JSON.parse(body.to_s)
        err = err["error"] if err.is_a?(Hash)
        if err.is_a?(Hash) && err["code"].is_a?(String)
          code = err["code"]
          message = err["message"] if err["message"].is_a?(String)
          details = err["details"] if err["details"].is_a?(Hash)
        end
      rescue JSON::ParserError
        # Not JSON: keep the body as the message.
      end
      class_for(status).new(message, status: status, code: code, details: details, headers: headers)
    end

    # @api private
    def self.class_for(status)
      case status
      when 400 then BadRequestError
      when 401 then AuthenticationError
      when 403 then PermissionDeniedError
      when 404 then NotFoundError
      when 409 then ConflictError
      when 410 then GoneError
      when 413 then PayloadTooLargeError
      when 415 then UnsupportedMediaTypeError
      when 422 then UnprocessableEntityError
      when 429 then RateLimitError
      else status >= 500 ? InternalServerError : APIError
      end
    end
  end

  class BadRequestError < APIError; end
  class AuthenticationError < APIError; end
  class PermissionDeniedError < APIError; end
  class NotFoundError < APIError; end
  class ConflictError < APIError; end
  class GoneError < APIError; end
  class PayloadTooLargeError < APIError; end
  class UnsupportedMediaTypeError < APIError; end
  class UnprocessableEntityError < APIError; end
  # A posting limit: the daily limit, or another post on that account too close in time.
  # Never retried: it won't clear in seconds.
  class RateLimitError < APIError; end
  class InternalServerError < APIError; end

  # The request never got an answer (network down, DNS, connection reset...).
  class APIConnectionError < Error; end

  # The request took longer than the timeout.
  class APITimeoutError < APIConnectionError; end
end
