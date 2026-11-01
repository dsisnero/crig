require "../../spec_helper"

# Upstream `providers/openai/responses_api/wire/tests.rs`: the ChatGPT dialect
# is a Responses gateway with its own contract. It always answers with an event
# stream, takes only the codex parameter subset, and rejects `system` roles in
# `input`, so every system message is lifted into top-level `instructions` — the
# gateway's own instructions leading the caller's, and never repeated.
#
# The cells read the request the provider actually sends, recorded by a local
# socket, rather than a private builder.
private CHATGPT_REPLY = %({"id":"resp_1","object":"response","created_at":0,"status":"completed","model":"gpt-5.4",) \
                        %("usage":{"input_tokens":1,"output_tokens":1,"total_tokens":2},"tools":[],) \
                        %("output":[{"type":"message","id":"msg_1","role":"assistant","status":"completed",) \
                        %("content":[{"type":"output_text","text":"hi","annotations":[]}]}]})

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
    context.response.print(CHATGPT_REPLY)
  end
  pending "the sandbox forbids binding a loopback socket" unless server
  server = server.as(LocalSpecServer)
  begin
    chatgpt_model(server.base_url).completion(chatgpt_history(messages))
    chatgpt_sent_body(server)
  ensure
    server.close
  end
end

private def chatgpt_default_instructions : String
  Crig::Providers::ChatGPT::DEFAULT_INSTRUCTIONS
end

describe Crig::Providers::ChatGPT do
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
end
