require "../../spec_helper"

# Upstream `providers/openai/responses_api/wire/tests.rs`: the ChatGPT dialect
# is a Responses gateway with its own contract. It always answers with an event
# stream, takes only the codex parameter subset, and rejects `system` roles in
# `input`, so every system message is lifted into top-level `instructions` — the
# gateway's own instructions leading the caller's, and never repeated.
#
# The cells read the request the provider actually sends, recorded by a local
# socket, rather than a private builder.

# The gateway answers every request with an event stream: a text delta, then the
# terminal event restating the turn. A unary call folds the same stream.
private def chatgpt_reply : String
  [
    %({"type":"response.output_text.delta","item_id":"msg_1","output_index":0,) +
      %("content_index":0,"sequence_number":1,"delta":"hi"}),
    %({"type":"response.completed","sequence_number":2,"response":{"id":"resp_1",) +
      %("object":"response","created_at":0,"status":"completed","model":"gpt-5.4",) +
      %("usage":{"input_tokens":1,"output_tokens":1,"total_tokens":2},"output":) +
      %([{"type":"message","id":"msg_1","role":"assistant","status":"completed",) +
      %("content":[{"type":"output_text","text":"hi","annotations":[]}]}],"tools":[]}}),
  ].map { |event| "data: #{event}\n\n" }.join
end

# The body the provider posted, parsed.
private def chatgpt_sent_body(server : LocalSpecServer) : JSON::Any
  server.requests.size.should eq(1)
  JSON.parse(server.requests.first.body)
end

private def chatgpt_model(base_url : String) : Crig::Providers::ChatGPT::ResponsesCompletionModel
  Crig::Providers::ChatGPT::Client.new("test-token", nil, base_url)
    .completion_model(Crig::Providers::ChatGPT::GPT_5_4)
end

private def chatgpt_history(messages : Array(Crig::Completion::Message)) : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequestBuilder.from_prompt("say hi")
    .messages(messages)
    .build
end

# One recorded call: the reply the gateway gives, and the body the provider
# posted for `messages` as history.
private def chatgpt_recorded(messages : Array(Crig::Completion::Message)) : JSON::Any
  server = LocalSpecServer.start do |context|
    context.response.content_type = "text/event-stream"
    context.response.print(chatgpt_reply)
  end
  server = server || raise "the loopback server could not bind"
  begin
    chatgpt_model(server.base_url).completion(chatgpt_history(messages))
    chatgpt_sent_body(server)
  ensure
    server.close
  end
end

# One recorded unary call, folded: the reply the gateway gives is an event
# stream, and the turn it states.
private def chatgpt_folded(
  messages : Array(Crig::Completion::Message) = [] of Crig::Completion::Message,
) : Crig::Completion::CompletionResponse(JSON::Any)
  chatgpt_replayed(messages) { |model, request| model.completion(request) }
end

private def chatgpt_replayed(
  messages : Array(Crig::Completion::Message),
  & : Crig::Providers::ChatGPT::ResponsesCompletionModel, Crig::Completion::Request::CompletionRequest -> T
) : T forall T
  server = LocalSpecServer.start do |context|
    context.response.content_type = "text/event-stream"
    context.response.print(chatgpt_reply)
  end
  server = server || raise "the loopback server could not bind"
  begin
    yield chatgpt_model(server.base_url), chatgpt_history(messages)
  ensure
    server.close
  end
end

private def chatgpt_default_instructions : String
  Crig::Providers::ChatGPT::DEFAULT_INSTRUCTIONS
end

# The headers one recorded call carried, as the gateway received them.
private def chatgpt_recorded_headers(
  account_id : String? = nil,
  calls : Int32 = 1,
) : Array(HTTP::Headers)
  server = LocalSpecServer.start do |context|
    context.response.content_type = "text/event-stream"
    context.response.print(chatgpt_reply)
  end
  server = server || raise "the loopback server could not bind"
  begin
    client = Crig::Providers::ChatGPT::Client.new("test-token", account_id, server.base_url)
    calls.times do
      client.completion_model(Crig::Providers::ChatGPT::GPT_5_4)
        .completion(chatgpt_history([] of Crig::Completion::Message))
    end
    server.requests.map(&.headers)
  ensure
    server.close
  end
end

describe Crig::Providers::ChatGPT do
  # The client produces the dialect's configuration (upstream `OpenAIConfig`),
  # and the wire built from it carries the caller identity the codex gateway
  # expects: an `originator`, its user agent, a session correlator that is
  # fresh for every request, and the account the token belongs to.
  describe "the configuration the client produces" do
    it "carries the caller identity and the account on every request" do
      requests = chatgpt_recorded_headers(account_id: "acct-1", calls: 2)
      requests.size.should eq(2)

      first, second = requests
      first["Authorization"].should eq("Bearer test-token")
      first["originator"].should eq(Crig::Providers::ChatGPT::DEFAULT_ORIGINATOR)
      first["user-agent"].should eq(Crig::Providers::ChatGPT::DEFAULT_USER_AGENT)
      first["ChatGPT-Account-Id"].should eq("acct-1")
      first["session_id"].should_not be_empty
      first["session_id"].should_not eq(second["session_id"]),
        "each request correlates itself"
    end

    it "states the dialect, the placement and the instructions it sends" do
      config = Crig::Providers::ChatGPT::Client.new("test-token", "acct-1").config
      config.dialect.name.should eq("chatgpt")
      config.completion_route.should eq(Crig::Providers::OpenAI::Wire::Route::Responses)
      config.instructions.should eq(chatgpt_default_instructions)
      config.system_instructions_placement.should eq(
        Crig::Providers::OpenAI::SystemInstructionsPlacement::AllInstructions
      )
      config.to_json.includes?("test-token").should be_false
    end
  end
  describe "dialect request rules" do
    it "sends only the codex parameter subset" do
      body = chatgpt_recorded([] of Crig::Completion::Message)

      body["temperature"]?.should be_nil
      body["max_output_tokens"]?.should be_nil
      body["top_p"]?.should be_nil
      # The gateway stores nothing, so the reasoning is asked for explicitly.
      body["store"]?.should eq(JSON.parse("false"))
      body["include"].should eq(JSON.parse(%(["reasoning.encrypted_content"])))
      body["instructions"].as_s.should eq(chatgpt_default_instructions)
    end

    it "always asks for a stream" do
      # A unary call still asks for the event stream the gateway answers with.
      chatgpt_recorded([] of Crig::Completion::Message)["stream"]?.should eq(JSON.parse("true"))
    end

    it "merges its instructions ahead of the caller's system message" do
      body = chatgpt_recorded([Crig::Completion::Message.system("Respond tersely.")])

      body["instructions"].as_s.should eq("#{chatgpt_default_instructions}\n\nRespond tersely.")
    end

    it "does not repeat instructions the caller already carries" do
      carried = "#{chatgpt_default_instructions}\n\nRespond tersely."
      body = chatgpt_recorded([Crig::Completion::Message.system(carried)])

      body["instructions"].as_s.should eq(carried)
    end

    it "lifts every system message out of the input" do
      history = [
        Crig::Completion::Message.system("System one"),
        Crig::Completion::Message.user("hi"),
        Crig::Completion::Message.system("Mid-conversation instruction"),
      ]
      body = chatgpt_recorded(history)

      body["instructions"].as_s.should eq(
        "#{chatgpt_default_instructions}\n\nSystem one\n\nMid-conversation instruction")
      # Only the non-system turns remain as input items.
      input = body["input"].as_a
      input.size.should eq(2)
      input.none? { |item| item["role"]?.try(&.as_s?) == "system" }.should be_true
    end
  end

  describe "the reply the gateway answers with" do
    it "folds the event stream a unary call is answered with" do
      response = chatgpt_folded

      response.provider.should eq("chatgpt")
      response.choice.first.text.try(&.text).should eq("hi")
      response.usage.total_tokens.should eq(2)
      # The terminal event's response object is the turn the reply states.
      response.response_id.should eq("resp_1")
      response.choice.first.native_item.try(&.["id"].as_s).should eq("msg_1")
      response.raw_response["id"]?.try(&.as_s?).should eq("resp_1")
    end

    it "folds the same native turn from unary and streamed driver calls" do
      unary = chatgpt_folded
      final, events = chatgpt_replayed([] of Crig::Completion::Message) do |model, request|
        wire = model.client.config.responses(model.model)
        transport = Crig::Driver::HttpTransport.new(Crig::HttpClient::Native.new(Crig::HttpClient.origin(model.client.base_url)))
        stream = Crig::Driver::Model.new(wire, transport).stream(request)
        delivered = [] of Crig::Streaming::StreamEvent
        while item = stream.next_item
          if event = item.event
            delivered << event
          end
        end
        {stream.finish, delivered}
      end
      events.select(&.event.text?).map(&.text).should eq(["hi"])
      final.choice.first.native_item.try(&.["id"].as_s).should eq("msg_1")
      final.provider.should eq("chatgpt")
      final.usage.total_tokens.should eq(2)
      final.response_id.should eq("resp_1")
      final.choice.should eq(unary.choice)
      final.usage.should eq(unary.usage)
      final.finish_reason.should eq(unary.finish_reason)
    end
  end
end
