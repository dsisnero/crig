require "../spec_helper"

# A recording `HttpClientExt` double for the driver's HTTP transport specs:
# every request it is handed is kept, and the reply is the canned one the spec
# configured. A streamed reply arrives on a buffered channel, so its frames are
# read one at a time as a live reply is.
class HttpTransportSpecClient
  include Crig::HttpClient::HttpClientExt

  # The requests handed to `send`, in order.
  getter unary_requests : Array(HTTP::Request)
  # The bodies handed to `send`, in order.
  getter unary_bodies : Array(Bytes)
  # The requests handed to `send_multipart`, in order.
  getter multipart_requests : Array(HTTP::Request)
  # The requests handed to `send_streaming`, in order.
  getter streaming_requests : Array(HTTP::Request)
  # The whole reply a unary send answers with.
  getter body : Bytes
  getter status : Int32
  getter headers : HTTP::Headers
  # The chunks a streamed reply yields, in order.
  getter chunks : Array(Bytes)
  getter streaming_status : Int32
  getter streaming_headers : HTTP::Headers
  # Whether the streamed reply ends with a transport failure instead of EOF.
  getter? stream_fails : Bool

  def initialize(
    @body : Bytes = Bytes.empty,
    @status : Int32 = 200,
    headers : HTTP::Headers? = nil,
    @chunks : Array(Bytes) = [] of Bytes,
    @streaming_status : Int32 = 200,
    streaming_headers : HTTP::Headers? = nil,
    @stream_fails : Bool = false,
    @failure : Crig::HttpClient::Error? = nil,
  )
    @headers = headers || HTTP::Headers{"Content-Type" => "application/json"}
    @streaming_headers = streaming_headers || HTTP::Headers{"Content-Type" => "text/event-stream"}
    @unary_requests = [] of HTTP::Request
    @unary_bodies = [] of Bytes
    @multipart_requests = [] of HTTP::Request
    @streaming_requests = [] of HTTP::Request
  end

  def send(req : HTTP::Request, body : Bytes = Bytes.empty) : Crig::HttpClient::Result(Crig::HttpClient::Response(Crig::HttpClient::LazyBytes), Crig::HttpClient::Error)
    @unary_requests << req
    @unary_bodies << body
    reply
  end

  def send_multipart(req : HTTP::Request, form : Crig::HttpClient::MultipartForm) : Crig::HttpClient::Result(Crig::HttpClient::Response(Crig::HttpClient::LazyBytes), Crig::HttpClient::Error)
    _ = form
    @multipart_requests << req
    reply
  end

  def send_streaming(req : HTTP::Request, body : Bytes = Bytes.empty) : Crig::HttpClient::Result(Crig::HttpClient::StreamingResponse, Crig::HttpClient::Error)
    _ = body
    @streaming_requests << req
    channel = Channel(Crig::HttpClient::Result(Bytes, Crig::HttpClient::Error)).new(@chunks.size + 2)
    chunks = @chunks
    fails = @stream_fails
    spawn do
      chunks.each { |chunk| channel.send(Crig::HttpClient::Result(Bytes, Crig::HttpClient::Error).ok(chunk)) }
      if fails
        channel.send(
          Crig::HttpClient::Result(Bytes, Crig::HttpClient::Error).err(
            Crig::HttpClient::Error.invalid_status_code_with_message(500, "mid-stream failure")
          )
        )
      end
      channel.close
    end
    Crig::HttpClient::Result(Crig::HttpClient::StreamingResponse, Crig::HttpClient::Error).ok(
      Crig::HttpClient::StreamingResponse.new(channel, @streaming_status, @streaming_headers.dup)
    )
  end

  private def reply : Crig::HttpClient::Result(Crig::HttpClient::Response(Crig::HttpClient::LazyBytes), Crig::HttpClient::Error)
    if failure = @failure
      return Crig::HttpClient::Result(Crig::HttpClient::Response(Crig::HttpClient::LazyBytes), Crig::HttpClient::Error).err(failure)
    end

    channel = Channel(Crig::HttpClient::Result(Bytes, Crig::HttpClient::Error)).new(1)
    body = @body
    spawn do
      channel.send(Crig::HttpClient::Result(Bytes, Crig::HttpClient::Error).ok(body))
      channel.close
    end
    Crig::HttpClient::Result(Crig::HttpClient::Response(Crig::HttpClient::LazyBytes), Crig::HttpClient::Error).ok(
      Crig::HttpClient::Response.new(
        Crig::HttpClient::LazyBody(Bytes).new(channel),
        @status,
        @headers.dup,
      )
    )
  end
end
