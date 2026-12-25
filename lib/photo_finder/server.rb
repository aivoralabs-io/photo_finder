# frozen_string_literal: true

require 'socket'
require 'stringio'
require_relative 'page'

module PhotoFinder
  # The page of keys on the computer of a developer: a small server on 127.0.0.1 only, till it is stopped or nobody comes for
  # an hour.
  class Server
    HOST = '127.0.0.1'
    IDLE = 3600
    # of one request: seconds, bytes of a line, lines
    WITHIN = 10
    LINE = 8 * 1024
    LINES = 100
    PHRASES = { 200 => 'OK', 303 => 'See Other', 400 => 'Bad Request', 403 => 'Forbidden', 404 => 'Not Found',
                422 => 'Unprocessable Content', 500 => 'Internal Server Error' }.freeze

    # port: 0 — any that is free
    def initialize(port: 0)
      @socket = TCPServer.new(HOST, port)
      @door = Page::Local.new(host: "#{HOST}:#{@socket.addr[1]}")
      @page = Page.new(@door)
      @last = PhotoFinder.now
    end

    # Works once: whoever opens it first is let in.
    def address = @door.address

    def run
      until @socket.closed? || PhotoFinder.now - @last > IDLE
        next unless @socket.wait_readable(1)

        client = @socket.accept
        @last = PhotoFinder.now
        Thread.new(client) { serve(_1) }
      end
    rescue IOError
      nil # it was stopped
    ensure
      stop
    end

    def stop = @socket.close

    private

    def serve(client)
      client.timeout = WITHIN
      env = read(client)
      code, headers, body = env ? @page.call(env) : [400, {}, []]
      body = body.join
      head = headers.merge('content-length' => body.bytesize, 'connection' => 'close')
      client.write("HTTP/1.1 #{code} #{PHRASES[code]}\r\n", *head.map { |name, value| "#{name}: #{value}\r\n" }, "\r\n")
      client.write(body) unless env && env['REQUEST_METHOD'] == 'HEAD'
    rescue SystemCallError, IOError
      nil # the browser went away
    ensure
      client.close
    end

    def read(client)
      verb, target = line(client).to_s.match(%r{\A([A-Z]+) (/\S*) HTTP/1\.[01]\z})&.captures
      headers = verb && headers(client) or return
      size = Integer(headers.fetch('content-length', '0'), 10, exception: false)
      return if size.nil? || !size.between?(0, Page::LARGEST) || headers.key?('transfer-encoding')

      path, query = target.split('?', 2)
      env = headers.to_h { |name, value| ["HTTP_#{name.upcase.tr('-', '_')}", value] }
      env.merge('REQUEST_METHOD' => verb, 'SCRIPT_NAME' => '', 'PATH_INFO' => path, 'QUERY_STRING' => query.to_s,
                'CONTENT_TYPE' => headers['content-type'], 'rack.url_scheme' => 'http',
                'rack.input' => StringIO.new(size.zero? ? '' : client.read(size).to_s))
    end

    def headers(client)
      found = {}
      LINES.times do
        text = line(client) or return
        return found if text.empty?

        name, value = text.split(':', 2)
        return if value.nil? || !name.match?(/\A[\w-]+\z/) || found.key?(name.downcase)

        found[name.downcase] = value.strip
      end
      nil
    end

    def line(client)
      text = client.gets("\n", LINE)
      text.chomp if text&.end_with?("\n")
    end
  end
end
