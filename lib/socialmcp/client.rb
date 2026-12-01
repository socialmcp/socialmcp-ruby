# frozen_string_literal: true

module SocialMCP
  # The SocialMCP API client. Safe to share between threads: each request opens its own connection.
  #
  #   client = SocialMCP::Client.new # reads SOCIALMCP_API_KEY
  #   client.posts.create(text: "Shipped dark mode today", networks: %w[x linkedin])
  class Client
    DEFAULT_BASE_URL = "https://getsocialmcp.com/api/v1"
    KEYS_URL = "https://getsocialmcp.com/app/settings?section=developers"
    RETRY_STATUSES = [408, 500, 502, 503, 504].freeze
    CONNECTION_ERRORS = [
      SystemCallError, IOError, EOFError, SocketError, Net::HTTPBadResponse, Net::ProtocolError,
      OpenSSL::SSL::SSLError
    ].freeze

    # @return [String]
    attr_reader :base_url
    # @return [Numeric] seconds before a request is abandoned
    attr_reader :timeout
    # @return [Integer] retries after a network error, timeout or 5xx
    attr_reader :max_retries

    # @return [Resources::Networks]
    attr_reader :networks
    # @return [Resources::Settings]
    attr_reader :settings
    # @return [Resources::Accounts]
    attr_reader :accounts
    # @return [Resources::PostingTimes]
    attr_reader :posting_times
    # @return [Resources::LoginLinks]
    attr_reader :login_links
    # @return [Resources::Posts]
    attr_reader :posts
    # @return [Resources::Media]
    attr_reader :media
    # @return [Resources::Uploads]
    attr_reader :uploads

    # @param api_key [String, nil] defaults to ENV["SOCIALMCP_API_KEY"]
    # @param base_url [String, nil] defaults to ENV["SOCIALMCP_BASE_URL"], then https://getsocialmcp.com/api/v1
    # @param timeout [Numeric] seconds, default 60
    # @param max_retries [Integer] default 2
    # @param default_headers [Hash{String => String}] extra headers sent with every request
    def initialize(api_key: nil, base_url: nil, timeout: 60, max_retries: 2, default_headers: {})
      api_key = presence(api_key) || presence(ENV.fetch("SOCIALMCP_API_KEY", nil))
      unless api_key
        raise Error, "No API key. Pass api_key: or set the SOCIALMCP_API_KEY environment variable. " \
                     "Create a key at #{KEYS_URL}"
      end
      # Net::HTTP would put the whole header, key included, in its error message.
      raise Error, "The API key has a line break or another control character in it." if api_key.match?(/[[:cntrl:]]/)

      # Kept in a closure, not an instance variable, so inspect, pp, YAML and Marshal never show it.
      @authorization = -> { "Bearer #{api_key}" }
      @base_url = (presence(base_url) || presence(ENV.fetch("SOCIALMCP_BASE_URL", nil)) || DEFAULT_BASE_URL)
                  .sub(%r{/+\z}, "")
      @timeout = timeout
      @max_retries = max_retries
      @default_headers = default_headers.dup.freeze

      @networks = Resources::Networks.new(self)
      @settings = Resources::Settings.new(self)
      @accounts = Resources::Accounts.new(self)
      @posting_times = Resources::PostingTimes.new(self)
      @login_links = Resources::LoginLinks.new(self)
      @posts = Resources::Posts.new(self)
      @media = Resources::Media.new(self)
      @uploads = Resources::Uploads.new(self)
    end

    # Who you are, your settings, connected accounts, and your plan with what you've used.
    # @return [Me]
    def me(request_options: {})
      Me.new(request(:get, "/me", options: request_options))
    end

    def inspect
      "#<#{self.class.name} base_url=#{@base_url.inspect}>"
    end

    # @api private
    #
    # Sends a request, retrying network errors, timeouts and 5xx. Returns the parsed JSON.
    #
    # @param url [String, nil] a full URL with no API key (upload links)
    # @param payload [Hash] one of body: (JSON), form: ({ content_type:, body: }), or raw: (a Proc
    #   returning a fresh IO on each attempt) with raw_size:
    def request(method, path, query: nil, url: nil, options: {}, **payload)
      options ||= {}
      max_retries = options.fetch(:max_retries, @max_retries)
      timeout = options.fetch(:timeout, @timeout)
      uri = URI(url || (@base_url + path))
      uri.query = URI.encode_www_form(query.compact) if query && !query.compact.empty?

      (0..max_retries).each do |attempt|
        last = attempt == max_retries
        begin
          res = perform(uri, method, timeout) { |req| fill(req, method, upload_link: !url.nil?, **payload) }
        rescue Timeout::Error, *CONNECTION_ERRORS => e
          raise connection_error(e, timeout) if last

          sleep(backoff(attempt))
          next
        end
        return parse(res.body) if res.is_a?(Net::HTTPSuccess)

        status = res.code.to_i
        headers = res.each_header.to_h
        raise APIError.from_response(status, res.body, headers) if last || !RETRY_STATUSES.include?(status)

        sleep(retry_after(headers["retry-after"]) || backoff(attempt))
      end
    end

    private

    def presence(value)
      value = value.to_s.strip
      value.empty? ? nil : value
    end

    def perform(uri, method, timeout)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = timeout
      http.read_timeout = timeout
      http.write_timeout = timeout
      http.max_retries = 0 # retries are ours, with backoff
      req = Net::HTTPGenericRequest.new(method.to_s.upcase, method != :get, true, uri.request_uri)
      yield req
      # The socket timeouts bound each read and write; this bounds the whole attempt, body included,
      # so a server sending a byte at a time can't hold the request open.
      Timeout.timeout(timeout) { http.start { |conn| conn.request(req) } }
    end

    def fill(req, method, upload_link:, body: nil, form: nil, raw: nil, raw_size: nil)
      headers_for(req, upload_link: upload_link)
      if body
        req["Content-Type"] = "application/json"
        req.body = json(body)
      elsif form
        req["Content-Type"] = form[:content_type]
        req.body = form[:body]
      elsif raw
        req["Content-Type"] = "application/octet-stream"
        req.content_length = raw_size
        req.body_stream = raw.call
      elsif method != :get
        req["Content-Length"] = "0"
      end
    end

    def json(body)
      JSON.generate(Util.to_wire(body))
    rescue JSON::GeneratorError, EncodingError => e
      raise Error, "Could not send the request as JSON: #{e.message}. Text must be valid UTF-8 " \
                   "(convert it with String#encode)."
    end

    def connection_error(error, timeout)
      return APITimeoutError.new("Request timed out after #{timeout} s.") if error.is_a?(Timeout::Error)

      APIConnectionError.new("Could not reach SocialMCP: #{error.message} (#{error.class})")
    end

    def headers_for(req, upload_link:)
      req["Accept"] = "application/json"
      # Upload links take no key and no extra headers: the link is the permission.
      return if upload_link

      # Default headers first, so they never replace the SDK's own (header names ignore case).
      @default_headers.each { |k, v| req[k] = v }
      req["User-Agent"] = "socialmcp-ruby/#{VERSION}"
      req["X-SocialMCP-Client"] = "ruby/#{VERSION}"
      req["Authorization"] = @authorization.call
    end

    def parse(body)
      return nil if body.nil? || body.empty?

      JSON.parse(body)
    rescue JSON::ParserError
      raise Error, "SocialMCP sent a response that isn't JSON: #{body[0, 200]}"
    end

    def backoff(attempt)
      base = [0.5 * (2**attempt), 8.0].min
      base * (0.75 + (rand * 0.25))
    end

    def retry_after(value)
      return nil if value.nil? || value.strip.empty?

      seconds = if value.strip.match?(/\A\d+(\.\d+)?\z/)
                  value.to_f
                else
                  Time.httpdate(value) - Time.now
                end
      seconds.clamp(0, 60)
    rescue ArgumentError
      nil
    end
  end
end
