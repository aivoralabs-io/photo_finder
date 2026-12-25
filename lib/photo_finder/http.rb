# frozen_string_literal: true

require 'ipaddr'
require 'net/http'
require 'openssl'
require 'socket'
require 'timeout'
require 'uri'

module PhotoFinder
  # The only way to the network. The address of a file comes from outside, so:
  #
  # - https only, port 443, no user and password in the address;
  # - every address the name leads to is public: not private, local, shared, multicast or kept for special use;
  # - the connection goes to the address that was checked, so an answer of DNS changed in between changes nothing;
  # - each redirect is checked in the same way; no proxy, no cookies;
  # - a limit of size and a limit of time for the whole request.
  module Http
    # Why an address is not asked. No address is told: a key may stand in it.
    class Refused < Error; end

    Response = Struct.new(:status, :headers, :body, :truncated, keyword_init: true) do
      def success? = status.between?(200, 299)
      def retry_after = headers['retry-after'].to_i
    end

    OPEN = 5
    READ = 15
    TRIES = 3
    REDIRECTS = 3
    # what the headers and the frames of the chunks may add to the limit of size
    ROOM = 64 * 1024
    # the addresses IANA keeps for special use
    DENIED = %w[
      0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.0.0.0/24 192.0.2.0/24 192.88.99.0/24
      192.168.0.0/16 198.18.0.0/15 198.51.100.0/24 203.0.113.0/24 224.0.0.0/4 240.0.0.0/4 2001::/23 2001:db8::/32 2002::/16
      3fff::/20
    ].map { IPAddr.new(_1) }.freeze
    # the only public part of IPv6
    GLOBAL_IPV6 = IPAddr.new('2000::/3').freeze
    FAILURES = [Timeout::Error, SystemCallError, SocketError, IOError, OpenSSL::SSL::SSLError, Net::HTTPBadResponse,
                Net::ProtocolError].freeze
    UNREACHABLE = [Net::OpenTimeout, SystemCallError].freeze

    # Counts what is read from the socket: a line of the headers is read without a limit otherwise.
    module Limited
      attr_writer :allowance

      private

      def rbuf_fill
        before = rbuf_size
        super
        @allowance -= rbuf_size - before
        raise Net::HTTPBadResponse, 'the answer is too large' if @allowance.negative?
      end
    end

    module_function

    # form or json: what is sent by a POST; else a GET.
    def request(url, headers: {}, form: nil, json: nil, max_bytes: 5 * 1024 * 1024, within: OPEN + READ, into: nil)
      uri = parse(url)
      Timeout.timeout(within, Net::ReadTimeout) do
        exchange(uri, addresses(uri.hostname), message(uri, headers, form, json), max_bytes, into)
      end
    end

    # By redirects too; the headers given are for the first host only: a key may be there.
    # into: a file the body goes to, when it is a success.
    def follow(url, headers: {}, max_bytes: 5 * 1024 * 1024, within: OPEN + READ, redirects: REDIRECTS, into: nil)
      first = parse(url).hostname
      ends = PhotoFinder.now + within
      loop do
        raise Net::ReadTimeout if (left = ends - PhotoFinder.now) <= 0

        response = request(url, headers: parse(url).hostname == first ? headers : {}, max_bytes: max_bytes, within: left,
                                into: into)
        target = response.headers['location'] if response.status.between?(300, 399)
        return response unless target
        raise Error, 'too many redirects' if (redirects -= 1).negative?

        url = joined(url, target)
      end
    end

    # WIKIMEDIA_CONTACT: how its people reach whoever runs the program, as their rules ask; told to nobody else.
    def user_agent(host)
      contact = PhotoFinder.config.key('WIKIMEDIA_CONTACT') if host.to_s.end_with?('.wikimedia.org')
      own = PhotoFinder.config.user_agent || "photo_finder/#{VERSION} (+https://github.com/aivoralabs-io/photo_finder)"
      contact ? "#{own} (#{contact})" : own
    end

    def joined(url, target)
      URI.join(url, target).to_s
    rescue URI::Error
      raise Refused, 'no such address'
    end

    def parse(url)
      uri = URI.parse(url.to_s.strip.gsub(/[^\x21-\x7E]/) { |sign| URI.encode_www_form_component(sign).sub('+', '%20') })
      raise Refused, 'not https' unless uri.is_a?(URI::HTTPS)
      raise Refused, 'a port of its own' unless uri.port == 443
      raise Refused, 'a name and a password in the address' if uri.userinfo
      raise Refused, 'no such address' if uri.hostname.to_s.empty?

      uri
    rescue URI::Error
      raise Refused, 'no such address'
    end

    # Every address the host leads to, when all are public.
    def addresses(host)
      found = resolved(host).map { IPAddr.new(_1.to_s.sub(/%.*\z/, '')) }
      raise Refused, 'the name leads nowhere' if found.empty?
      raise Refused, 'a private address' unless found.all? { public?(_1) }

      found.sort_by { _1.ipv6? ? 1 : 0 }.map(&:to_s).uniq
    rescue IPAddr::Error
      raise Refused, 'no such address'
    end

    def public?(ip)
      return false if ip.ipv6? && !GLOBAL_IPV6.include?(ip)

      DENIED.none? { |network| network.family == ip.family && network.include?(ip) }
    end

    def resolved(host)
      return Array(PhotoFinder.config.resolver.call(host)) if PhotoFinder.config.resolver

      Addrinfo.getaddrinfo(host, 443, nil, :STREAM).map(&:ip_address)
    rescue SocketError
      raise Busy, "#{host}: the name leads nowhere"
    end

    def message(uri, headers, form, json)
      # no compressed answer: a small one could grow far over the limit
      sent = { 'User-Agent' => user_agent(uri.hostname), 'Accept' => 'application/json',
               'Accept-Encoding' => 'identity' }.merge(headers)
      message = (form || json ? Net::HTTP::Post : Net::HTTP::Get).new(uri, sent)
      message.set_form_data(form) if form
      if json
        message.content_type = 'application/json'
        message.body = JSON.generate(json)
      end
      message
    end

    def exchange(uri, addresses, message, max_bytes, into)
      http = connect(uri, addresses)
      limit!(http, max_bytes)
      answer = nil
      body = String.new(encoding: Encoding::BINARY)
      truncated = false
      read = 0
      catch(:enough) do
        http.request(message) do |response|
          answer = response
          sink = into && response.is_a?(Net::HTTPSuccess) ? into : body
          response.read_body do |chunk|
            room = max_bytes - read
            sink << chunk.b.byteslice(0, room)
            read += chunk.bytesize
            next unless chunk.bytesize > room

            truncated = true
            throw :enough
          end
        end
      end
      Response.new(status: answer.code.to_i, headers: answer.to_hash.transform_values do
        _1.join(', ')
      end, body: body, truncated: truncated)
    ensure
      http.finish if http&.started?
    end

    # To one of the checked addresses, never to the name.
    def connect(uri, addresses)
      failure = nil
      addresses.first(TRIES).each do |address|
        http = Net::HTTP.new(uri.hostname, uri.port, nil) # nil: no proxy of the environment
        http.ipaddr = address
        http.use_ssl = true
        http.open_timeout = OPEN
        http.read_timeout = READ
        http.max_retries = 0
        return http.start
      rescue *UNREACHABLE => e
        failure = e
      end
      raise failure
    end

    def limit!(http, max_bytes)
      socket = http.instance_variable_get(:@socket)
      return unless socket.is_a?(Net::BufferedIO)

      socket.extend(Limited)
      socket.allowance = max_bytes + (max_bytes / 8) + ROOM
    end
  end
end
