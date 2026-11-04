require "../../spec_helper"

# The HTTP transport from `driver/http_transport.rs` (upstream #2538): any
# `HttpClientExt` sends a wire's `Encoded` request and delivers the reply as
# `WireFrame`s. It owns the HTTP facts a wire and a decoder must not: the
# content-type default, the event-stream `Accept` header, the content-type
# check an SSE wire asks for, the provider request id, the status and headers a
# failure keeps, the whole body as the reply's document, and framing the body
# into frames — buffered for a unary reply, arriving one chunk at a time for a
# streamed one.
private def transport_wire(
  client : HttpTransportSpecClient,
) : Crig::Driver::HttpTransport(HttpTransportSpecClient)
  Crig::Driver::HttpTransport.new(client)
end

private def transport_request(
  framing : Crig::HttpClient::Framing = Crig::HttpClient::Framing::Whole,
  request_id_header : String? = "x-request-id",
  relaxed : Bool = false,
  route : String? = nil,
  body : String = "{}",
  resource : String = "https://api.invalid/v1/chat/completions",
  headers : HTTP::Headers? = nil,
  multipart : Bool = false,
) : Crig::Wire::Encoded
  encoded_body = if multipart
                   Crig::Wire::Body.multipart(
                     Crig::HttpClient::MultipartForm.new(
                       [Crig::HttpClient::Part.text("purpose", "fine-tune")],
                       "boundary",
                     )
                   )
                 else
                   Crig::Wire::Body.new(body.to_slice)
                 end

  Crig::Wire::Encoded.new(
    HTTP::Request.new("POST", resource, headers || HTTP::Headers.new),
    framing,
    request_id_header: request_id_header,
    relaxed_content_type: relaxed,
    route: route,
    body: encoded_body,
  )
end

private def transport_open(
  client : HttpTransportSpecClient,
  payload : Crig::Wire::Encoded,
  mode : Crig::Wire::Mode = Crig::Wire::Mode::Unary,
) : Crig::Wire::Opened(Crig::HttpClient::WireFrame)
  transport_wire(client).send(payload, Crig::Wire::Exchange.new(mode)).open
end

private def transport_frames(opened : Crig::Wire::Opened(Crig::HttpClient::WireFrame)) : Array(Crig::HttpClient::WireFrame)
  opened.frames.to_a
end

describe "Driver HTTP transport (v0.43)" do
  it "sends nothing until the opening is read" do
    client = HttpTransportSpecClient.new(body: %({"text":"hi"}).to_slice)
    opening = transport_wire(client).send(transport_request, Crig::Wire::Exchange.new(Crig::Wire::Mode::Unary))

    client.unary_requests.should be_empty
    opening.open
    client.unary_requests.size.should eq(1)
  end

  it "defaults a byte body's content type and asks for an event stream only when the reply is one" do
    whole = HttpTransportSpecClient.new
    transport_open(whole, transport_request)
    whole.unary_requests[0].headers["Content-Type"]?.should eq("application/json")
    whole.unary_requests[0].headers["Accept"]?.should be_nil

    streamed = HttpTransportSpecClient.new(
      body: "data: {}\n\n".to_slice,
      headers: HTTP::Headers{"Content-Type" => "text/event-stream"},
    )
    transport_open(streamed, transport_request(framing: Crig::HttpClient::Framing::Sse))
    streamed.unary_requests[0].headers["Accept"]?.should eq("text/event-stream")
  end

  it "keeps a content type and accept header the wire set itself" do
    client = HttpTransportSpecClient.new(
      body: "data: {}\n\n".to_slice,
      headers: HTTP::Headers{"Content-Type" => "text/event-stream"},
    )
    headers = HTTP::Headers{
      "Content-Type" => "application/json; charset=utf-8",
      "Accept"       => "text/event-stream; q=0.9",
    }
    transport_open(client, transport_request(framing: Crig::HttpClient::Framing::Sse, headers: headers))

    client.unary_requests[0].headers["Content-Type"]?.should eq("application/json; charset=utf-8")
    client.unary_requests[0].headers["Accept"]?.should eq("text/event-stream; q=0.9")
  end

  it "reads a whole reply as one frame and its body as the document" do
    body = %({"text":"hi"})
    client = HttpTransportSpecClient.new(
      body: body.to_slice,
      headers: HTTP::Headers{"Content-Type" => "application/json", "x-request-id" => "req_1"},
    )

    opened = transport_open(client, transport_request)

    transport_frames(opened).should eq([Crig::HttpClient::WireFrame.text(body)])
    opened.document.should eq(JSON.parse(body))
    opened.status.should eq(200)
    opened.headers.try(&.["Content-Type"]?).should eq("application/json")
    opened.request_id.should eq("req_1")
    opened.route.should eq("/v1/chat/completions")
    client.unary_bodies[0].should eq(%({}).to_slice)
  end

  it "frames a unary event stream into its non-blank events" do
    client = HttpTransportSpecClient.new(
      body: "data: one\n\ndata: \n\ndata: two\n\n".to_slice,
      headers: HTTP::Headers{"Content-Type" => "text/event-stream"},
    )

    opened = transport_open(client, transport_request(framing: Crig::HttpClient::Framing::Sse))

    transport_frames(opened).map(&.as_str).should eq(["one", "two"])
    # An event stream is not one JSON document, so there is no whole body.
    opened.document.should be_nil
  end

  it "frames a unary NDJSON reply into its lines, including an unterminated last one" do
    client = HttpTransportSpecClient.new(body: %({"a":1}\n{"b":2}).to_slice)

    opened = transport_open(client, transport_request(framing: Crig::HttpClient::Framing::Ndjson))

    transport_frames(opened).map(&.as_str).should eq([%({"a":1}), %({"b":2})])
  end

  it "leaves a reply with no frames to the driver" do
    client = HttpTransportSpecClient.new(body: Bytes.empty)

    opened = transport_open(client, transport_request)

    transport_frames(opened).should be_empty
    opened.document.should be_nil
    opened.status.should eq(200)
  end

  it "fails a reply whose content type is not the event stream an SSE wire asked for" do
    client = HttpTransportSpecClient.new(
      body: %({"error":"nope"}).to_slice,
      headers: HTTP::Headers{"Content-Type" => "application/json"},
    )

    error = expect_raises(Crig::ProviderError) do
      transport_open(client, transport_request(framing: Crig::HttpClient::Framing::Sse))
    end

    # The wrong endpoint is a transport fault, not the provider's verdict: the
    # error names what was wrong and carries no provider response.
    error.kind.should eq(Crig::ErrorKind::Http)
    error.message.to_s.should contain("content type")
    error.message.to_s.should contain("application/json")
    error.provider_response.should be_nil
  end

  it "refuses a reply that names no content type unless the wire relaxed it" do
    strict = HttpTransportSpecClient.new(body: "data: {}\n\n".to_slice, headers: HTTP::Headers.new)
    expect_raises(Crig::ProviderError) do
      transport_open(strict, transport_request(framing: Crig::HttpClient::Framing::Sse))
    end

    relaxed = HttpTransportSpecClient.new(body: "data: {}\n\n".to_slice, headers: HTTP::Headers.new)
    opened = transport_open(
      relaxed,
      transport_request(framing: Crig::HttpClient::Framing::Sse, relaxed: true),
    )
    transport_frames(opened).map(&.as_str).should eq(["{}"])
  end

  it "preserves a non-success reply's status, body, headers and request id" do
    body = %({"error":{"message":"slow down"}})
    client = HttpTransportSpecClient.new(
      body: body.to_slice,
      status: 429,
      headers: HTTP::Headers{"Content-Type" => "application/json", "x-request-id" => "req_9"},
    )

    error = expect_raises(Crig::ProviderError) do
      transport_open(client, transport_request)
    end

    error.kind.should eq(Crig::ErrorKind::ProviderResponse)
    error.provider_response_status.should eq(429)
    error.provider_response_body.should eq(body)
    error.provider_request_id.should eq("req_9")
    error.provider_response_headers.try(&.["x-request-id"]?).should eq("req_9")
    error.retryable?.should be_true
  end

  it "preserves a transport-reported failure's status, body and headers" do
    headers = HTTP::Headers{"Content-Type" => "text/plain", "x-request-id" => "req_5"}
    client = HttpTransportSpecClient.new(
      failure: Crig::HttpClient::Error.invalid_status_code_with_details(503, "unavailable", headers),
    )

    error = expect_raises(Crig::ProviderError) do
      transport_open(client, transport_request)
    end

    error.kind.should eq(Crig::ErrorKind::ProviderResponse)
    error.provider_response_status.should eq(503)
    error.provider_response_body.should eq("unavailable")
    error.provider_response_headers.try(&.["x-request-id"]?).should eq("req_5")
    error.provider_request_id.should eq("req_5")
  end

  it "maps a transport failure that names no status to an HTTP error" do
    client = HttpTransportSpecClient.new(failure: Crig::HttpClient::Error.protocol("connection refused"))

    error = expect_raises(Crig::ProviderError) do
      transport_open(client, transport_request)
    end

    error.kind.should eq(Crig::ErrorKind::Http)
    error.provider_response.should be_nil
    error.retryable?.should be_false
  end

  it "reads the request id from the header the wire names, and an empty one as no id" do
    named = HttpTransportSpecClient.new(headers: HTTP::Headers{"x-request-id" => "req_2"})
    transport_open(named, transport_request).request_id.should eq("req_2")

    empty = HttpTransportSpecClient.new(headers: HTTP::Headers{"x-request-id" => ""})
    transport_open(empty, transport_request).request_id.should be_nil

    unnamed = HttpTransportSpecClient.new(headers: HTTP::Headers{"x-request-id" => "req_3"})
    transport_open(unnamed, transport_request(request_id_header: nil)).request_id.should be_nil
  end

  it "streams a reply's frames as they arrive and ends at EOF" do
    client = HttpTransportSpecClient.new(
      chunks: ["data: one\n\n".to_slice, "data: two\n\n".to_slice],
      streaming_headers: HTTP::Headers{"Content-Type" => "text/event-stream", "x-request-id" => "req_4"},
    )

    opened = transport_open(client, transport_request(framing: Crig::HttpClient::Framing::Sse), Crig::Wire::Mode::Streaming)

    transport_frames(opened).map(&.as_str).should eq(["one", "two"])
    opened.status.should eq(200)
    opened.request_id.should eq("req_4")
    opened.route.should eq("/v1/chat/completions")
    # A streamed reply has no whole document to keep.
    opened.document.should be_nil
    client.streaming_requests.size.should eq(1)
    client.unary_requests.should be_empty
  end

  it "rejects a non-success streamed reply before any frame" do
    client = HttpTransportSpecClient.new(
      chunks: ["data: one\n\n".to_slice],
      streaming_status: 502,
      streaming_headers: HTTP::Headers{"Content-Type" => "text/plain", "x-request-id" => "req_6"},
    )

    error = expect_raises(Crig::ProviderError) do
      transport_open(client, transport_request(framing: Crig::HttpClient::Framing::Sse), Crig::Wire::Mode::Streaming)
    end

    error.kind.should eq(Crig::ErrorKind::ProviderResponse)
    error.provider_response_status.should eq(502)
    error.provider_response_body.should eq("data: one\n\n")
    error.provider_request_id.should eq("req_6")
  end

  it "refuses to open a streamed reply for a multipart request" do
    client = HttpTransportSpecClient.new

    error = expect_raises(Crig::ProviderError) do
      transport_open(
        client,
        transport_request(framing: Crig::HttpClient::Framing::Sse, multipart: true),
        Crig::Wire::Mode::Streaming,
      )
    end

    error.kind.should eq(Crig::ErrorKind::Request)
    error.message.to_s.should contain("multipart request cannot open a streamed reply")
    client.streaming_requests.should be_empty
  end

  it "ends a stream whose transport fails mid-reply" do
    client = HttpTransportSpecClient.new(
      chunks: ["data: one\n\n".to_slice],
      stream_fails: true,
      headers: HTTP::Headers{"Content-Type" => "text/event-stream"},
    )

    opened = transport_open(client, transport_request(framing: Crig::HttpClient::Framing::Sse), Crig::Wire::Mode::Streaming)
    frames = opened.frames.each

    frames.next.as(Crig::HttpClient::WireFrame).as_str.should eq("one")
    expect_raises(Crig::ProviderError) { frames.next }
    expect_raises(Crig::ProviderError) { frames.next }
  end

  it "reads a whole-framed reply as a unary one even in streaming mode" do
    body = %({"text":"hi"})
    client = HttpTransportSpecClient.new(body: body.to_slice)

    opened = transport_open(client, transport_request, Crig::Wire::Mode::Streaming)

    transport_frames(opened).should eq([Crig::HttpClient::WireFrame.text(body)])
    opened.document.should eq(JSON.parse(body))
    client.streaming_requests.should be_empty
    client.unary_requests.size.should eq(1)
  end

  it "sends a multipart body through the multipart path" do
    client = HttpTransportSpecClient.new(body: %({"ok":true}).to_slice)

    opened = transport_open(client, transport_request(multipart: true))

    # The reply's route is the concrete request path; the wire's declared
    # template groups observations, which arrive with Phase 6.
    opened.route.should eq("/v1/chat/completions")
    client.multipart_requests.size.should eq(1)
    client.unary_requests.should be_empty
  end
end
