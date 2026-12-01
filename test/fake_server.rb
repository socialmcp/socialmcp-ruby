# frozen_string_literal: true

require "json"
require "socket"
require "uri"

# A real HTTP server on a local socket standing in for the SocialMCP API. Routes answer in order
# of registration; every request is recorded in #seen.
class FakeServer
  Seen = Struct.new(:verb, :path, :query, :raw_query, :headers, :body, :json, keyword_init: true)

  # What a handler answers with.
  class Response
    attr_reader :socket

    def initialize(socket)
      @socket = socket
      @done = false
    end

    def reply(status, body = {}, headers = {})
      payload = body.is_a?(String) ? body : JSON.generate(body)
      head = { "content-type" => "application/json" }.merge(headers)
      head["content-length"] = payload.bytesize.to_s
      head["connection"] = "close"
      lines = ["HTTP/1.1 #{status} X"] + head.map { |k, v| "#{k}: #{v}" }
      socket.write("#{lines.join("\r\n")}\r\n\r\n#{payload}")
      @done = true
    end

    # Drop the connection without answering.
    def destroy
      @done = true
    end

    # Answer nothing and keep the connection open (the client times out).
    def hang
      @hang = true
    end

    def done? = @done
    def hang? = @hang
  end

  attr_reader :seen

  def initialize
    @server = TCPServer.new("127.0.0.1", 0)
    @seen = []
    @routes = []
    @hanging = []
    @lock = Mutex.new
    @thread = Thread.new { accept_loop }
  end

  def port = @server.addr[1]
  def origin = "http://127.0.0.1:#{port}"
  def url = "#{origin}/api/v1"

  # Answer +times+ requests (default: all) to method + path (a String or Regexp).
  # +handler+ is a Hash ({ status:, body:, headers: }) or a block taking (seen, response).
  def on(method, path, handler = nil, times: Float::INFINITY, &block)
    handler ||= block
    route = { verb: method, path: path, times: times, handler: handler }
    @lock.synchronize { @routes << route }
  end

  def close
    @thread.kill
    @hanging.each { |s| s.close unless s.closed? }
    @server.close
  end

  private

  def accept_loop
    loop do
      socket = @server.accept
      Thread.new(socket) { |s| handle(s) }
    end
  rescue IOError, Errno::EBADF
    nil
  end

  def handle(socket)
    seen = read_request(socket)
    return socket.close unless seen

    route = @lock.synchronize do
      @seen << seen
      r = @routes.find { |x| x[:verb] == seen.verb && matches?(x[:path], seen.path) }
      if r
        r[:times] -= 1
        @routes.delete(r) if r[:times] <= 0
      end
      r
    end
    res = Response.new(socket)
    if route.nil?
      res.reply(404, { error: { code: "no_route", message: "#{seen.verb} #{seen.path}" } })
    elsif route[:handler].is_a?(Hash)
      h = route[:handler]
      res.reply(h[:status] || 200, h.fetch(:body, {}), h[:headers] || {})
    else
      route[:handler].call(seen, res)
    end
    if res.hang?
      @hanging << socket
    else
      socket.close
    end
  rescue IOError, SystemCallError
    socket.close unless socket.closed?
  end

  def matches?(pattern, path)
    pattern.is_a?(Regexp) ? pattern.match?(path) : pattern == path
  end

  def read_request(socket)
    line = socket.gets("\r\n")
    return nil unless line

    method, target = line.split
    headers = {}
    while (h = socket.gets("\r\n")) && h != "\r\n"
      name, value = h.split(":", 2)
      headers[name.strip.downcase] = value.strip
    end
    body = read_body(socket, headers)
    uri = URI("http://x#{target}")
    query = URI.decode_www_form(uri.query || "").to_h
    json = headers["content-type"].to_s.start_with?("application/json") ? JSON.parse(body) : nil
    Seen.new(verb: method, path: uri.path, query: query, raw_query: uri.query, headers: headers, body: body,
             json: json)
  end

  def read_body(socket, headers)
    if headers["transfer-encoding"] == "chunked"
      body = String.new(encoding: Encoding::BINARY)
      while (size = socket.gets("\r\n").to_i(16)).positive?
        body << socket.read(size)
        socket.read(2)
      end
      socket.read(2)
      body
    else
      socket.read(headers["content-length"].to_i).to_s.b
    end
  end
end
