require "../../spec_helper"

# The bundled HTTP client (upstream `rig_reqwest::ReqwestClient`'s
# `HttpClientExt`, #2538): any wire's `Encoded` request travels over Crystal's
# `HTTP::Client`. It is the transport's other half — the transport owns the
# headers, framing and content-type rules, while this client owns the socket,
# the reply's status/headers, and reading the body whole or chunk by chunk.
private def native_request(
  path : String = "/v1/chat/completions",
  headers : HTTP::Headers? = nil,
) : HTTP::Request
  HTTP::Request.new(
    "POST",
    path,
    headers || HTTP::Headers{"Authorization" => "Bearer test-key", "Content-Type" => "application/json"},
  )
end

describe Crig::HttpClient::Native do
  it "sends the request's method, target, headers and body and returns its reply" do
    server = LocalSpecServer.start do |context|
      context.response.status_code = 200
      context.response.content_type = "application/json"
      context.response.headers["x-reply"] = "yes"
      context.response.print(%({"ok":true}))
    end
    next unless server

    result = Crig::HttpClient::Native.new(server.base_url)
      .send(native_request, %({"model":"m"}).to_slice)

    result.error.should be_nil
    response = result.value.not_nil!
    response.status_code.should eq(200)
    response.headers["x-reply"]?.should eq("yes")
    response.body.receive.unwrap.should eq(%({"ok":true}).to_slice)

    sent = server.requests.first
    sent.method.should eq("POST")
    sent.path.should eq("/v1/chat/completions")
    sent.headers["Authorization"]?.should eq("Bearer test-key")
    sent.body.should eq(%({"model":"m"}))
    server.close
  end

  it "preserves a non-success reply's status, body and headers as the error" do
    body = %({"error":{"message":"slow down"}})
    server = LocalSpecServer.start do |context|
      context.response.status_code = 429
      context.response.content_type = "application/json"
      context.response.headers["x-request-id"] = "req_1"
      context.response.print(body)
    end
    next unless server

    result = Crig::HttpClient::Native.new(server.base_url).send(native_request, Bytes.empty)

    result.value.should be_nil
    error = result.error.not_nil!
    error.non_success_status.should eq(429)
    error.non_success_body.should eq(body)
    error.non_success_headers.try(&.["x-request-id"]?).should eq("req_1")
    server.close
  end

  it "reports a connection failure as an instance error, not a status error" do
    error = Crig::HttpClient::Native.new("http://127.0.0.1:1")
      .send(native_request, Bytes.empty).error.not_nil!

    error.kind.instance?.should be_true
    error.non_success_status.should be_nil
  end

  it "encodes a multipart form with its own boundary and parts" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/json"
      context.response.print(%({"ok":true}))
    end
    next unless server

    form = Crig::HttpClient::MultipartForm.new(
      [
        Crig::HttpClient::Part.text("purpose", "fine-tune"),
        Crig::HttpClient::Part.bytes("file", "audio".to_slice).filename("a.mp3").content_type("audio/mpeg"),
      ],
      "spec-boundary",
    )
    result = Crig::HttpClient::Native.new(server.base_url)
      .send_multipart(native_request("/v1/audio/transcriptions"), form)

    result.error.should be_nil
    sent = server.requests.first
    sent.headers["Content-Type"]?.should eq("multipart/form-data; boundary=spec-boundary")
    sent.body.should contain("--spec-boundary")
    sent.body.should contain(%(name="purpose"))
    sent.body.should contain("fine-tune")
    sent.body.should contain(%(filename="a.mp3"))
    sent.body.should contain("audio/mpeg")
    server.close
  end

  it "streams a reply's body in chunks with its status and headers first" do
    # The server holds its second event until the client has read the first,
    # so a body read only at the end of the reply cannot pass.
    released = Channel(Nil).new(1)
    server = LocalSpecServer.start do |context|
      context.response.content_type = "text/event-stream"
      context.response.headers["x-request-id"] = "req_2"
      context.response.print("data: one\n\n")
      context.response.flush
      released.receive
      context.response.print("data: two\n\n")
    end
    next unless server

    result = Crig::HttpClient::Native.new(server.base_url).send_streaming(native_request)

    result.error.should be_nil
    response = result.value.not_nil!
    response.status_code.should eq(200)
    response.headers["x-request-id"]?.should eq("req_2")

    text = ""
    while !text.includes?("data: one")
      chunk = response.receive
      break unless value = chunk.value
      text += String.new(value)
    end
    # The first event arrived while the server still held the second.
    text.should contain("data: one")

    released.send(nil)
    while chunk = response.receive?
      if value = chunk.value
        text += String.new(value)
      end
    end
    text.should contain("data: two")
    server.close
  end

  it "rejects a non-success streamed reply with its status, body and headers" do
    server = LocalSpecServer.start do |context|
      context.response.status_code = 503
      context.response.content_type = "text/plain"
      context.response.headers["x-request-id"] = "req_3"
      context.response.print("unavailable")
    end
    next unless server

    result = Crig::HttpClient::Native.new(server.base_url).send_streaming(native_request)

    result.value.should be_nil
    error = result.error.not_nil!
    error.non_success_status.should eq(503)
    error.non_success_body.should eq("unavailable")
    error.non_success_headers.try(&.["x-request-id"]?).should eq("req_3")
    server.close
  end

  it "reports a streamed connection failure before the reply opens" do
    error = Crig::HttpClient::Native.new("http://127.0.0.1:1")
      .send_streaming(native_request).error.not_nil!

    error.kind.instance?.should be_true
    error.non_success_status.should be_nil
  end
end
