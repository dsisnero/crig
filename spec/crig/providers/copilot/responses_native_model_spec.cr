require "../../../spec_helper"

private alias CPMC = Crig::Completion

private def copilot_native_model_reply
  %({"id":"resp_copilot","object":"response","created_at":0,"status":"completed","model":"reported","output":[{"type":"message","id":"msg_reply","status":"completed","role":"assistant","content":[{"type":"output_text","text":"done","annotations":[]}]}]})
end

describe "Copilot public model native Responses" do
  it "uses native input on both modes with panel and edits envelopes" do
    [false, true].each do |streaming|
      server = LocalSpecServer.start do |context|
        context.response.headers["x-request-id"] = "reply-request"
        if streaming
          context.response.content_type = "text/event-stream"
          context.response.print(%(data: {"type":"response.completed","sequence_number":1,"response":#{copilot_native_model_reply}}\n\n))
        else
          context.response.content_type = "application/json"
          context.response.print(copilot_native_model_reply)
        end
      end
      raise "localhost required" unless server
      begin
        client = Crig::Providers::Copilot::Client.new("session-token", server.base_url)
        model = client.completion_model("gpt-5.3-codex")
        item = JSON.parse(%({"type":"message","id":"msg_native","phase":"commentary","vendor":"kept"}))
        turn = CPMC::Message.assistant(CPMC::AssistantMessage.new([CPMC::AssistantContent.text("answer").with_native(item)], CPMC::Origin.new("openai.responses", "copilot", "effective-codex"), CPMC::StopReason.stop))
        request = CPMC::Request::CompletionRequest.new(chat_history: [CPMC::Message.user("q"), turn], model: "effective-codex", preamble: "rules", max_tokens: 17_i64)
        [model.with_panel_intent, model.with_edits_intent].each do |configured|
          if streaming
            stream = configured.stream(request)
            stream.each_item { |_| }
            stream.stream_final.not_nil!.provider_request_id.should eq("reply-request")
          else
            reply = configured.completion(request)
            reply.provider_request_id.should eq("reply-request")
            reply.origin.api.as_str.should eq("openai.responses")
            reply.origin.model.should eq("effective-codex")
          end
        end
        sent = server.requests
        sent.size.should eq(2)
        sent.map { |entry| entry.headers["openai-intent"] }.should eq(%w[conversation-panel conversation-edits])
        sent[0].headers["x-request-id"].should_not eq(sent[1].headers["x-request-id"])
        sent.each do |entry|
          entry.path.should eq("/responses")
          entry.headers["Authorization"].should eq("Bearer session-token")
          entry.headers["X-Initiator"].should eq("agent")
          entry.headers["editor-version"].should eq(Crig::Providers::Copilot::EDITOR_VERSION)
          body = JSON.parse(entry.body)
          body["model"].as_s.should eq("effective-codex")
          body["max_output_tokens"].as_i.should eq(17)
          body["input"][0]["content"][0]["text"].as_s.should eq("rules")
          body["input"][2].should eq(item)
          body["stream"]?.should eq(streaming ? JSON::Any.new(true) : nil)
        end
      ensure
        server.close
      end
    end
  end

  it "derives vision and initiator headers from the prepared history" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/json"
      context.response.print(copilot_native_model_reply)
    end
    raise "localhost required" unless server
    begin
      model = Crig::Providers::Copilot::Client.new("session-token", server.base_url).completion_model("gpt-5.3-codex").with_edits_intent
      image = CPMC::UserContent.new(CPMC::UserContent::Kind::Image, image: CPMC::Image.new(CPMC::DocumentSourceKind.file_id("file-image")))
      failed = CPMC::Message.assistant(CPMC::AssistantMessage.new([CPMC::AssistantContent.text("failed")], CPMC::Origin.new("openai.responses", "copilot", "gpt-5.3-codex"), CPMC::StopReason.error("failed")))
      model.completion(CPMC::Request::CompletionRequest.new(chat_history: [CPMC::Message.user([image]), failed]))
      sent = server.requests.first
      sent.headers["openai-intent"].should eq("conversation-edits")
      sent.headers["X-Initiator"].should eq("user")
      sent.headers["copilot-vision-request"]?.should be_nil
      input = JSON.parse(sent.body)["input"].as_a
      input.size.should eq(1)
      input[0]["content"][0]["text"].as_s.should eq(CPMC::History::IMAGE_UNSENDABLE)
      model.completion(CPMC::Request::CompletionRequest.new(chat_history: [CPMC::Message.user([CPMC::UserContent.image_url("https://example.invalid/image.png")])]))
      server.requests[1].headers["copilot-vision-request"].should eq("true")
    ensure
      server.close
    end
  end
  it "runs a host envelope once without also running the dialect envelope" do
    calls = 0
    config = Crig::Providers::OpenAI::OpenAIConfig.with_key(Crig::Providers::OpenAI::Wire::Dialects::COPILOT, "session-token")
    wire = config.completion("gpt-5.3-codex").with_headers do |provider, request, headers|
      calls += 1
      provider.headers.each { |name, value| headers[name] = value }
      request.model.should eq("gpt-5.3-codex")
      headers["host-envelope"] = "custom"
    end
    transport = WireSpecStreamTransport.new([Crig::HttpClient::WireFrame.text(copilot_native_model_reply)])
    Crig::Driver::Model.new(wire, transport).call(CPMC::Request::CompletionRequest.new(chat_history: [CPMC::Message.user("q")]))
    calls.should eq(1)
    headers = transport.payloads.first.request.headers
    headers["host-envelope"].should eq("custom")
    headers["Authorization"].should eq("Bearer session-token")
    headers["editor-version"]?.should be_nil
    headers["x-request-id"]?.should be_nil
  end
end
