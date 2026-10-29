require "http/client"
require "uri"
require "./multipart"

module Crig
  module HttpClient
    # The bundled HTTP client (upstream `rig_reqwest::ReqwestClient`, #2538):
    # Crystal's `HTTP::Client` behind the `HttpClientExt` contract a transport
    # sends through. It owns the socket and the reply's status and headers; the
    # transport owns the headers a wire asks for, the content-type rules and
    # the framing, so a wire's request travels unchanged.
    #
    # A wire's request names a path (the host belongs to the client, as it does
    # for the legacy provider clients), and an absolute target is sent as given.
    # A non-success reply is rejected with the status, body and headers it
    # carries (upstream's `non_success_status_error`), while a failure to reach
    # the server is an instance error: a caller can tell a provider's verdict
    # from a transport fault. `send`/`send_multipart` read the reply whole and
    # hand it back lazily; `send_streaming` delivers its body chunk by chunk as
    # it arrives.
    class Native
      include HttpClientExt

      # Bytes read off a streamed reply per chunk.
      CHUNK_SIZE = 16 * 1024
      # Chunks a streamed reply may run ahead of its reader before the pump
      # waits.
      STREAM_CHUNKS = 64

      # The root a path-only request is resolved against.
      getter base_url : String
      getter read_timeout : Time::Span
      getter connect_timeout : Time::Span

      def initialize(
        @base_url : String,
        @read_timeout : Time::Span = 60.seconds,
        @connect_timeout : Time::Span = 10.seconds,
      )
      end

      def send(req : HTTP::Request, body : Bytes = Bytes.empty) : Result(Response(LazyBytes), Error)
        buffered(req, body, req.headers)
      rescue ex
        Result(Response(LazyBytes), Error).err(Error.instance(ex))
      end

      # Send a multipart form: the form decides the boundary, so the request
      # advertises it whatever content type the wire set (a JSON type over a
      # multipart body would be a lie).
      def send_multipart(req : HTTP::Request, form : MultipartForm) : Result(Response(LazyBytes), Error)
        boundary, body = form.encode
        headers = req.headers.dup
        headers["Content-Type"] = "multipart/form-data; boundary=#{boundary}"
        buffered(req, body, headers)
      rescue ex
        Result(Response(LazyBytes), Error).err(Error.instance(ex))
      end

      # Open a reply and deliver its body as it arrives. The status and headers
      # are read before any chunk, so a rejected reply is an error here rather
      # than a payload the reader has to interpret.
      def send_streaming(req : HTTP::Request, body : Bytes = Bytes.empty) : Result(StreamingResponse, Error)
        head = Channel(Result(Head, Error)).new(1)
        chunks = Channel(Result(Bytes, Error)).new(STREAM_CHUNKS)
        spawn { pump(req, body, head, chunks) }

        result = head.receive
        if opened = result.value
          return Result(StreamingResponse, Error).ok(
            StreamingResponse.new(chunks, opened.status, opened.headers)
          )
        end

        chunks.close
        Result(StreamingResponse, Error).err(
          result.error || Error.protocol("the client closed a reply it never opened")
        )
      rescue ex
        Result(StreamingResponse, Error).err(Error.instance(ex))
      end

      # What a reply says before its body: the status and headers a reader
      # needs up front.
      private record Head,
        status : Int32,
        headers : HTTP::Headers

      private def buffered(req : HTTP::Request, body : Bytes, headers : HTTP::Headers) : Result(Response(LazyBytes), Error)
        uri = target(req)
        client = client(uri)
        begin
          response = client.exec(req.method, uri.request_target, headers, body)

          if (200..299).includes?(response.status_code)
            Result(Response(LazyBytes), Error).ok(
              Response.new(lazy(response.body), response.status_code, response.headers)
            )
          else
            Result(Response(LazyBytes), Error).err(
              Error.invalid_status_code_with_details(response.status_code, response.body, response.headers)
            )
          end
        ensure
          # The client is one-shot: a keep-alive socket would otherwise outlive
          # the only request that could reuse it.
          client.close
        end
      end

      # Read the request in a fiber so the caller can read the reply while it
      # arrives: the head goes over one channel, the body over another.
      private def pump(
        req : HTTP::Request,
        body : Bytes,
        head : Channel(Result(Head, Error)),
        chunks : Channel(Result(Bytes, Error)),
      ) : Nil
        opened = false
        uri = target(req)
        client(uri).exec(req.method, uri.request_target, req.headers, body) do |response|
          status = response.status_code
          headers = response.headers.dup
          unless (200..299).includes?(status)
            head.send(Result(Head, Error).err(
              Error.invalid_status_code_with_details(status, response.body_io.gets_to_end, headers)
            ))
            next
          end

          opened = true
          head.send(Result(Head, Error).ok(Head.new(status, headers)))
          buffer = Bytes.new(CHUNK_SIZE)
          while (read = response.body_io.read(buffer)) > 0
            # The reader takes the chunk later, so it must own its bytes: the
            # read buffer is reused by the next chunk.
            chunks.send(Result(Bytes, Error).ok(buffer[0, read].dup))
          end
        end
      rescue ex
        error = Error.instance(ex)
        # Before the head, the opening failed; after it, the body did.
        if opened
          send_quietly(chunks, Result(Bytes, Error).err(error))
        else
          send_quietly(head, Result(Head, Error).err(error))
        end
      ensure
        chunks.close
      end

      # A reader that walked away (or a channel already closed) must not turn
      # a transport failure into one about the channel.
      private def send_quietly(channel, value) : Nil
        return if channel.closed?

        channel.send(value)
      rescue Channel::ClosedError
      end

      private def client(uri : URI) : HTTP::Client
        client = HTTP::Client.new(uri)
        client.read_timeout = @read_timeout
        client.connect_timeout = @connect_timeout
        client
      end

      # The URL a request targets: an absolute target is sent as given, a path
      # resolves against the client's root.
      private def target(req : HTTP::Request) : URI
        resource = req.resource
        return URI.parse(resource) if resource.starts_with?("http://") || resource.starts_with?("https://")

        URI.parse("#{@base_url.rstrip('/')}/#{resource.lstrip('/')}")
      end

      private def lazy(body : String) : LazyBytes
        channel = Channel(Result(Bytes, Error)).new(1)
        bytes = body.to_slice
        spawn do
          channel.send(Result(Bytes, Error).ok(bytes))
          channel.close
        end
        LazyBody(Bytes).new(channel)
      end
    end
  end
end
