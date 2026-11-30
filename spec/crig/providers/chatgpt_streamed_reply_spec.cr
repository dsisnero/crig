require "../../spec_helper"

# The codex gateway answers every request with an event stream, so even a unary
# call folds one. Its terminal `response.completed` object is the reply's
# document: `raw` is exactly that object, carrying the fields rig does not
# normalize, and the turn's content comes from the deltas either way. The
# document is the wire's reassembler's (upstream
# `providers/openai/responses_api/streaming/document.rs`), so it is the frame as
# the provider stated it — not the typed model's serialization of it.
private CHATGPT_ASSEMBLED_OUTPUT = <<-SSE
data: {"type":"response.output_text.delta","delta":"hi"}

data: {"type":"response.completed","response":{"id":"resp_chatgpt_raw","object":"response","created_at":1,"status":"completed","error":null,"incomplete_details":null,"instructions":null,"max_output_tokens":null,"model":"gpt-5.4","service_tier":"default","usage":{"input_tokens":1,"input_tokens_details":{"cached_tokens":0},"output_tokens":1,"output_tokens_details":{"reasoning_tokens":0},"total_tokens":2},"output":[{"type":"message","id":"msg_chatgpt_raw","status":"completed","role":"assistant","content":[{"type":"output_text","annotations":[],"text":"hi"}]}],"tools":[]}}

data: [DONE]
SSE

private CHATGPT_ASSEMBLED_TERMINAL = <<-JSON
{"id":"resp_chatgpt_raw","object":"response","created_at":1,"status":"completed","error":null,"incomplete_details":null,"instructions":null,"max_output_tokens":null,"model":"gpt-5.4","service_tier":"default","usage":{"input_tokens":1,"input_tokens_details":{"cached_tokens":0},"output_tokens":1,"output_tokens_details":{"reasoning_tokens":0},"total_tokens":2},"output":[{"type":"message","id":"msg_chatgpt_raw","status":"completed","role":"assistant","content":[{"type":"output_text","annotations":[],"text":"hi"}]}],"tools":[]}
JSON

# The same turn with an empty terminal `output`: the deltas are the only place
# the content exists, and no item event finishes one, so the document is the
# terminal object as stated. A recorded shape, not a synthetic one.
private CHATGPT_EMPTY_OUTPUT = <<-SSE
data: {"type":"response.output_text.delta","delta":"hi"}

data: {"type":"response.completed","response":{"id":"resp_chatgpt_raw","object":"response","created_at":1,"status":"completed","error":null,"incomplete_details":null,"instructions":null,"max_output_tokens":null,"model":"gpt-5.4","service_tier":"default","usage":{"input_tokens":1,"input_tokens_details":{"cached_tokens":0},"output_tokens":1,"output_tokens_details":{"reasoning_tokens":0},"total_tokens":2},"output":[],"tools":[]}}

data: [DONE]
SSE

private CHATGPT_EMPTY_TERMINAL = <<-JSON
{"id":"resp_chatgpt_raw","object":"response","created_at":1,"status":"completed","error":null,"incomplete_details":null,"instructions":null,"max_output_tokens":null,"model":"gpt-5.4","service_tier":"default","usage":{"input_tokens":1,"input_tokens_details":{"cached_tokens":0},"output_tokens":1,"output_tokens_details":{"reasoning_tokens":0},"total_tokens":2},"output":[],"tools":[]}
JSON

# One unary call whose reply is the codex gateway's event stream.
private def chatgpt_folded(body : String) : Crig::Completion::CompletionResponse(JSON::Any)
  server = LocalSpecServer.start do |context|
    context.response.content_type = "text/event-stream"
    context.response.print(body)
  end
  server = server || raise "the loopback server could not bind"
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
      {
        {"assembled output", CHATGPT_ASSEMBLED_OUTPUT, CHATGPT_ASSEMBLED_TERMINAL},
        {"empty output", CHATGPT_EMPTY_OUTPUT, CHATGPT_EMPTY_TERMINAL},
      }.each do |(label, body, terminal)|
        response = chatgpt_folded(body.as(String))

        # The capture is the frame the provider stated, field for field — the
        # typed model would normalize a content part's empty `annotations` back
        # in, and a replay's document is no place for that.
        raw = response.raw_response
        raw.should eq(JSON.parse(terminal.as(String)))
        raw["service_tier"].as_s.should eq("default")

        # And the typed model reads the capture back, which is what a replay
        # does.
        typed = Crig::Providers::OpenAI::CompletionResponsePayload.from_json(raw.to_json)
        typed.id.should eq("resp_chatgpt_raw")

        response.choice.compact_map(&.text).map(&.text).should eq(["hi"])
        if raw["output"].as_a.empty?
          response.choice.first.native_item.should be_nil
        else
          response.choice.first.native_item.should eq(raw["output"][0])
        end
        response.usage.total_tokens.should eq(2)
        response.response_id.should eq("resp_chatgpt_raw")
        response.provider.should eq("chatgpt")
        label.should_not be_nil
      end
    end
  end
end
