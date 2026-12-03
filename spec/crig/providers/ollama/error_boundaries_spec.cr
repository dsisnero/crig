require "../../../support/ollama_native"

describe "Ollama public native error boundaries" do
  it "fails a 200 in-band error with its message in unary and streamed modes" do
    [false, true].each do |streamed|
      server = LocalSpecServer.start do |context|
        context.response.content_type = streamed ? "application/x-ndjson" : "application/json"
        context.response.print(%({"error":"model runner has unexpectedly stopped"}) + (streamed ? "\n" : ""))
      end
      raise "localhost required" unless server
      begin
        model = Crig::Providers::Ollama::Client.from_config(Crig::Providers::Ollama::OllamaConfig.new(server.base_url)).native_completion_model("llama3")
        error = expect_raises(Crig::ProviderError, /unexpectedly stopped/) do
          streamed ? model.stream(OllamaNative.request).finish : model.completion(OllamaNative.request)
        end
        error.retryable?.should be_false
      ensure
        server.close
      end
    end
  end

  it "keeps refused streamed status, body, headers and retry classification" do
    server = LocalSpecServer.start do |context|
      context.response.status_code = 429
      context.response.headers["retry-after"] = "7"
      context.response.print(%({"error":"rate limited"}))
    end
    raise "localhost required" unless server
    begin
      model = Crig::Providers::Ollama::Client.from_config(Crig::Providers::Ollama::OllamaConfig.new(server.base_url)).native_completion_model("llama3")
      error = expect_raises(Crig::ProviderError) { model.stream(OllamaNative.request).finish }
      error.provider_response_status.should eq(429)
      error.provider_response_body.should eq(%({"error":"rate limited"}))
      error.provider_response_headers.try(&.["retry-after"]).should eq("7")
      error.retryable?.should be_true
    ensure
      server.close
    end
  end

  it "refuses malformed raw params and unprepared unsupported content" do
    request = Crig::Completion::Request::CompletionRequest.new(chat_history: [Crig::Completion::Message.user("hi")], additional_params: JSON.parse("true"))
    error = expect_raises(Crig::EncodeError, /additional_params.*object/) { OllamaNative.sent(request) }
    error.provider_error.kind.request?.should be_true
    request = Crig::Completion::Request::CompletionRequest.new(chat_history: [Crig::Completion::Message.user(Crig::Completion::UserContent.video_url("https://example.com/a"))])
    error = expect_raises(Crig::EncodeError, /video/) { OllamaNative.wire.encode(request, Crig::Wire::Mode::Unary) }
    error.provider_error.kind.request?.should be_true
  end
end

describe "Ollama partial native history" do
  it "keeps a failed or cut stream canonical and replayable without inventing native items" do
    [false, true].each do |failed|
      frames = [Crig::HttpClient::WireFrame.text(OllamaNative.record(JSON.parse(%({"thinking":"step","content":"partial"}))).to_json)]
      frames << Crig::HttpClient::WireFrame.text(%({"error":"out of memory"})) if failed
      stream = Crig::Driver::Model.new(OllamaNative.wire, WireSpecStreamTransport.new(frames)).stream(OllamaNative.request)
      expect_raises(Crig::ProviderError) { stream.finish }
      partial = stream.partial
      OllamaNative.blocks(partial).should eq([{"reasoning", "step"}, {"text", "partial"}])
      partial.choice.all? { |block| block.native_item.nil? }.should be_true
      request = OllamaNative.request
      request.chat_history << (partial.message || raise "partial message")
      # Failed turns are skipped by the pinned shared adapter. An explicit
      # continuation keeps the canonical partial under its original provenance.
      OllamaNative.sent(request)["messages"].should eq(JSON.parse(%([{"role":"user","content":"hi"}])))
      continued = OllamaNative.request
      continued.chat_history << OllamaNative::C::Message.assistant(partial.continued(partial.choice))
      body = OllamaNative.sent(continued)
      body["messages"][1]["content"].as_s.should eq("partial")
      body["messages"][1]["thinking"].as_s.should eq("step")
    end
  end
end
