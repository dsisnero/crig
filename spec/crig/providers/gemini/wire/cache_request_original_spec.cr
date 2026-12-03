require "../../../../support/gemini_native"

describe "native GenerateContent cache request original" do
  it "a_bad_handle_or_a_conflict_is_rejected_before_the_request_goes_out" do
    [{nil, false, "abc123", ["cachedContents/<id>"]}, {"you are a helpful assistant", false, "cachedContents/abc123", ["system instruction", "cachedContents/abc123"]}, {nil, true, "cachedContents/abc123", ["tools"]}].each do |(system, tools, handle, fragments)|
      request = Crig::Completion::Request::CompletionRequest.new(chat_history: [Crig::Completion::Message.user("q")], preamble: system, tools: tools ? [GeminiNative.tool] : [] of Crig::Completion::ToolDefinition)
      transport = WireSpecStreamTransport.new([] of Crig::HttpClient::WireFrame)
      driver = Crig::Driver::Model.new(GeminiNative.wire.with_cached_content(handle), transport)
      error = expect_raises(Crig::ProviderError) { driver.call(request) }
      error.kind.request?.should be_true
      fragments.each { |fragment| error.message.to_s.should contain(fragment) }
      transport.payloads.should be_empty
    end
  end
end
