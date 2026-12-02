require "../../../support/cohere_native"

# The raw indexed decoder owns acceptance and errors after typed-reader retirement.
describe "Cohere native and routed error boundaries" do
  it "fails malformed JSON and retains unknown events" do
    decoder = Crig::Providers::Cohere::Wire::ChatDecoder.new
    decoder.classify(Crig::HttpClient::WireFrame.text("{not json")).kind.corrupt?.should be_true
    decoder.classify(Crig::HttpClient::WireFrame.text(%({"type":"future","payload":1}))).kind.unknown?.should be_true
  end

  it "fails known events addressed to missing or unopened blocks" do
    [%({"type":"content-start"}), %({"type":"content-delta","index":0}), %({"type":"content-end","index":0}), %({"type":"tool-call-delta","index":0})].each do |frame|
      expect_raises(Crig::ProviderError) { CohereNative.decode([JSON.parse(frame)], true) }
    end
  end

  it "rejects reserved and negative indices" do
    ["1048576", "-1", "18446744073709551615"].each do |index|
      frame = Crig::HttpClient::WireFrame.text(%({"type":"content-start","index":#{index}}))
      driver = Crig::Driver::Model.new(CohereNative.wire, WireSpecStreamTransport.new([frame]))
      expect_raises(Crig::ProviderError) { driver.stream(CohereNative.request).finish }
    end
  end

  it "keeps success-status error envelope text through either route" do
    Crig::Providers::Cohere::ChatRoute.values.each do |route|
      server = LocalSpecServer.start do |context|
        context.response.content_type = "application/json"
        context.response.print(%({"message":"invalid api token"}))
      end
      raise "localhost required" unless server
      begin
        model = Crig::Providers::Cohere::Client.new("key", server.base_url).completion_model(CohereNative::MODEL).with_route(route)
        expect_raises(Crig::ProviderError, /invalid api token/) { model.completion(CohereNative.request) }
      ensure
        server.close
      end
    end
  end

  it "keeps a refused streamed request's status, body, headers and retryability" do
    server = LocalSpecServer.start do |context|
      context.response.status_code = 503
      context.response.headers["retry-after"] = "3"
      context.response.content_type = "application/json"
      context.response.print(%({"message":"overloaded"}))
    end
    raise "localhost required" unless server
    begin
      model = Crig::Providers::Cohere::Client.new("key", server.base_url).completion_model(CohereNative::MODEL)
      error = expect_raises(Crig::ProviderError) { model.stream(CohereNative.request).finish }
      error.provider_response_status.should eq(503)
      error.provider_response_body.should eq(%({"message":"overloaded"}))
      error.provider_response_headers.try(&.["retry-after"]).should eq("3")
      error.retryable?.should be_true
    ensure
      server.close
    end
  end

  it "keeps an unended native stream truncated with a canonical partial response" do
    driver = Crig::Driver::Model.new(CohereNative.wire, WireSpecStreamTransport.new([
      Crig::HttpClient::WireFrame.text(%({"type":"content-start","index":0,"delta":{"message":{"content":{"type":"text","text":"partial"}}}})),
    ]))
    stream = driver.stream(CohereNative.request)
    expect_raises(Crig::ProviderError) { stream.finish }
    stream.partial.choice.first.text.try(&.text).should eq("partial")
    stream.partial.choice.first.native_item.should be_nil
  end
end
