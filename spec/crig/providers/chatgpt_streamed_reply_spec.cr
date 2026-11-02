require "../../spec_helper"

# Upstream `providers/openai/responses_api/wire/tests.rs`'s
# `a_chatgpt_reply_captures_the_terminal_response_object_as_raw`: the codex
# gateway answers every request with an event stream, so even a unary call folds
# one. Its terminal `response.completed` object *is* the reply document — `raw`
# must be exactly that, carrying the fields rig does not normalize — and the
# turn's content comes from the deltas either way.
private CHATGPT_ASSEMBLED_OUTPUT = <<-SSE
data: {"type":"response.output_text.delta","delta":"hi"}

data: {"type":"response.completed","response":{"id":"resp_chatgpt_raw","object":"response","created_at":1,"status":"completed","error":null,"incomplete_details":null,"instructions":null,"max_output_tokens":null,"model":"gpt-5.4","service_tier":"default","usage":{"input_tokens":1,"input_tokens_details":{"cached_tokens":0},"output_tokens":1,"output_tokens_details":{"reasoning_tokens":0},"total_tokens":2},"output":[{"type":"message","id":"msg_chatgpt_raw","status":"completed","role":"assistant","content":[{"type":"output_text","annotations":[],"text":"hi"}]}],"tools":[]}}

data: [DONE]
SSE

# The same turn with an empty terminal `output`: the deltas are the only place
# the content exists. A recorded shape, not a synthetic one.
private CHATGPT_EMPTY_OUTPUT = <<-SSE
data: {"type":"response.output_text.delta","delta":"hi"}

data: {"type":"response.completed","response":{"id":"resp_chatgpt_raw","object":"response","created_at":1,"status":"completed","error":null,"incomplete_details":null,"instructions":null,"max_output_tokens":null,"model":"gpt-5.4","service_tier":"default","usage":{"input_tokens":1,"input_tokens_details":{"cached_tokens":0},"output_tokens":1,"output_tokens_details":{"reasoning_tokens":0},"total_tokens":2},"output":[],"tools":[]}}

data: [DONE]
SSE

# One unary call whose reply is the codex gateway's event stream.
private def chatgpt_folded(body : String) : Crig::Completion::CompletionResponse(JSON::Any)
  server = LocalSpecServer.start do |context|
    context.response.content_type = "text/event-stream"
    context.response.print(body)
  end
  pending "the sandbox forbids binding a loopback socket" unless server
  server = server.as(LocalSpecServer)
  begin
    client = Crig::Providers::ChatGPT::Client.new("test-token", nil, server.base_url)
    client.completion_model(Crig::Providers::ChatGPT::GPT_5_4).completion(
      Crig::Completion::Request::CompletionRequestBuilder.from_prompt("say hi").build)
  ensure
    server.close
  end
end

describe Crig::Providers::ChatGPT do
  describe "unary call over the codex event stream" do
    it "captures the terminal response object as raw" do
      [{"assembled output", CHATGPT_ASSEMBLED_OUTPUT}, {"empty output", CHATGPT_EMPTY_OUTPUT}].each do |(label, body)|
        response = chatgpt_folded(body.as(String))

        # The capture is exactly what the wire type serializes to, so a replay
        # can read it back.
        raw = response.raw_response
        typed = Crig::Providers::OpenAI::CompletionResponsePayload.from_json(raw.to_json)
        typed.to_json_value.should eq(raw)
        raw["service_tier"].as_s.should eq("default")
        typed.id.should eq("resp_chatgpt_raw")

        response.choice.should eq([Crig::Completion::AssistantContent.text("hi")])
        response.usage.total_tokens.should eq(2)
        response.response_id.should eq("resp_chatgpt_raw")
        response.provider.should eq("chatgpt")
        label.should_not be_nil
      end
    end
  end
end
