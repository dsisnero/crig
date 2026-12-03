module Crig::Providers::Anthropic
  # Adapt a supplied Crystal HTTP client without buffering its streamed body.
  class BoundHttpClient
    include Crig::HttpClient::HttpClientExt
    alias H = Crig::HttpClient
    alias Head = {Int32, HTTP::Headers}
    @lock = Mutex.new

    def initialize(@client : HTTP::Client)
    end

    def send(req : HTTP::Request, body : Bytes = Bytes.empty) : H::Result(H::Response(H::LazyBytes), H::Error)
      response = @lock.synchronize { @client.exec(req.method, req.resource, req.headers, body) }
      unless response.success?
        return H::Result(H::Response(H::LazyBytes), H::Error).err(H::Error.invalid_status_code_with_details(response.status_code, response.body, response.headers))
      end
      channel = Channel(H::Result(Bytes, H::Error)).new(1)
      channel.send(H::Result(Bytes, H::Error).ok(response.body.to_slice))
      channel.close
      H::Result(H::Response(H::LazyBytes), H::Error).ok(H::Response.new(H::LazyBytes.new(channel), response.status_code, response.headers))
    rescue ex
      H::Result(H::Response(H::LazyBytes), H::Error).err(H::Error.instance(ex))
    end

    def send_multipart(req : HTTP::Request, form : H::MultipartForm) : H::Result(H::Response(H::LazyBytes), H::Error)
      boundary, body = form.encode
      headers = req.headers.dup
      headers["Content-Type"] = "multipart/form-data; boundary=#{boundary}"
      send(HTTP::Request.new(req.method, req.resource, headers), body)
    end

    def send_streaming(req : HTTP::Request, body : Bytes = Bytes.empty) : H::Result(H::StreamingResponse, H::Error)
      head = Channel(H::Result(Head, H::Error)).new(1)
      chunks = Channel(H::Result(Bytes, H::Error)).new(64)
      spawn { pump(req, body, head, chunks) }
      result = head.receive
      if opened = result.value
        H::Result(H::StreamingResponse, H::Error).ok(H::StreamingResponse.new(chunks, opened[0], opened[1]))
      else
        H::Result(H::StreamingResponse, H::Error).err(result.error || H::Error.protocol("the client closed before its headers"))
      end
    end

    private def pump(req : HTTP::Request, body : Bytes, head : Channel(H::Result(Head, H::Error)), chunks : Channel(H::Result(Bytes, H::Error))) : Nil
      opened = false
      @lock.synchronize do
        @client.exec(req.method, req.resource, req.headers, body) do |response|
          unless response.success?
            head.send(H::Result(Head, H::Error).err(H::Error.invalid_status_code_with_details(response.status_code, response.body_io.gets_to_end, response.headers)))
            next
          end
          opened = true
          head.send(H::Result(Head, H::Error).ok({response.status_code, response.headers.dup}))
          buffer = Bytes.new(16 * 1024)
          while (read = response.body_io.read(buffer)) > 0
            chunks.send(H::Result(Bytes, H::Error).ok(buffer[0, read].dup))
          end
        end
      end
    rescue ex
      error = H::Error.instance(ex)
      if opened
        chunks.send(H::Result(Bytes, H::Error).err(error)) unless chunks.closed?
      else
        head.send(H::Result(Head, H::Error).err(error)) unless head.closed?
      end
    ensure
      chunks.close
    end
  end
end
