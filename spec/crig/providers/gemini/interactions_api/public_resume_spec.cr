require "../../../../support/gemini_interactions_native"

private alias IR = GeminiInteractionsNative

describe "public Interactions stored continuation and resume" do
  it "posts a stored result without local calls or declarations" do
    server = LocalSpecServer.start do |context|
      context.response.content_type = "application/json"
      context.response.print(%({"id":"int_1","model":"#{IR::MODEL}","status":"completed","steps":[{"type":"model_output","content":[{"type":"text","text":"18"}]}]}))
    end
    raise "localhost required" unless server
    begin
      result = IR::C::Message.from(IR::C::ToolResult.new(Crig::Completion::CallId.from_wire("c_1"), "add", [IR::C::ToolResultContent.text("18")]))
      request = IR.request([result]).provider_option(IR::G::Extension::GeminiOptions.new.interactions(IR::G::Extension::InteractionsOptions.new.previous_interaction_id("int_0")))
      response = IR::G::Client.new("key", server.base_url).interactions(IR::MODEL).call(request)
      response.choice.first.text.not_nil!.text.should eq("18")
      body = JSON.parse(server.requests.first.body)
      body["previous_interaction_id"].as_s.should eq("int_0")
      body["input"].should eq(JSON.parse(%([{"type":"function_result","name":"add","call_id":"c_1","result":"18"}])))
      body.as_h.has_key?("tools").should be_false
    ensure
      server.close
    end
  end

  it "polls and resumes bodyless reads with an encoded cursor and restores signed model history" do
    resources = [] of String
    methods = [] of String
    server = LocalSpecServer.start do |context|
      resources << context.request.resource
      methods << context.request.method
      streamed = context.request.query.to_s.includes?("stream=true")
      steps = JSON.parse(%([{"type":"thought","signature":"c2ln"},{"type":"model_output","content":[{"type":"text","text":"done"}]}])).as_a
      context.response.content_type = streamed ? "text/event-stream" : "application/json"
      if streamed
        context.response.print("data: {\"event_type\":\"interaction.created\",\"interaction\":{\"model\":\"#{IR::MODEL}\",\"status\":\"in_progress\"}}\n\n")
        steps.each_with_index do |step, index|
          context.response.print("data: #{{"event_type" => "step.start", "index" => index, "step" => step}.to_json}\n\n")
          context.response.print("data: #{{"event_type" => "step.stop", "index" => index}.to_json}\n\n")
        end
        context.response.print("data: {\"event_type\":\"interaction.completed\",\"interaction\":{\"id\":\"int_1\",\"status\":\"completed\"}}\n\n")
      else
        context.response.print({"id" => "int_1", "model" => IR::MODEL, "status" => "completed", "steps" => steps}.to_json)
      end
    end
    raise "localhost required" unless server
    begin
      client = IR::G::Client.new("key", server.base_url)
      whole = client.interaction("int_1").call(IR.request)
      streamed = client.interaction_resumed("int_1", "event +/&?").stream(IR.request).finish
      [whole, streamed].each do |response|
        response.origin.model.should eq(IR::MODEL)
        response.choice.first.native_item.not_nil!["signature"].as_s.should eq("c2ln")
        IR.replayed(response).size.should eq(2)
      end
      streamed.choice.should eq(whole.choice)
      methods.should eq(["GET", "GET"])
      resources.first.should eq("/v1beta/interactions/int_1")
      query = HTTP::Params.parse(URI.parse(resources.last).query.not_nil!)
      query["stream"].should eq("true")
      query["last_event_id"].should eq("event +/&?")
      query["alt"].should eq("sse")
      server.requests.each { |record| record.body.should be_empty }
    ensure
      server.close
    end
  end

  it "keeps partial canonical text after failure or truncation and requires explicit continuation" do
    [false, true].each do |failed|
      server = LocalSpecServer.start do |context|
        context.response.content_type = "text/event-stream"
        context.response.print("data: {\"event_type\":\"step.delta\",\"index\":0,\"delta\":{\"type\":\"text\",\"text\":\"partial\"}}\n\n")
        context.response.print("data: {\"event_type\":\"error\",\"error\":{\"message\":\"boom\"}}\n\n") if failed
      end
      raise "localhost required" unless server
      begin
        stream = IR::G::Client.new("key", server.base_url).interactions(IR::MODEL).stream(IR.request)
        expect_raises(Crig::ProviderError) { stream.finish }
        partial = stream.partial
        partial.choice.first.text.not_nil!.text.should eq("partial")
        partial.choice.first.native_item.should be_nil
        request = IR.request([IR::C::Message.user("q"), partial.message.not_nil!])
        IR.sent(request)["input"].as_a.size.should eq(1)
        request = IR.request([IR::C::Message.user("q"), IR::C::Message.assistant(partial.continued(partial.choice))])
        IR.sent(request)["input"][1].should eq(JSON.parse(%({"type":"model_output","content":[{"type":"text","text":"partial"}]})))
      ensure
        server.close
      end
    end
  end
end
