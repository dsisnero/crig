require "../../../spec_helper"

private def terminal_response(document : String) : Crig::Completion::CompletionResponse(JSON::Any)
  wire = Crig::Providers::OpenAI::OpenAIConfig
    .with_key(Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "key")
    .responses("gpt-5.4")
  request = Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("hi")],
  )
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  Crig::Providers::OpenAI.decode_terminal_response(wire, prepared, JSON.parse(document))
end

module Crig::Providers::OpenAI
  # A whole Responses document folded by the wire's own decoder: the documents a
  # provider sends and the canonical reply they become.
  describe "a terminal Responses document" do
    it "normalizes completed response identity, model, and stop status" do
      response = terminal_response(%({
        "id":"resp_123", "object":"response", "created_at":0,
        "status":"completed", "model":"gpt-5.4", "tools":[],
        "output":[{
          "type":"message", "id":"msg_456", "status":"completed", "role":"assistant",
          "content":[{"type":"output_text", "annotations":[], "text":"done"}]
        }]
      }))

      # The documented message id is the reply's origin-provenance, not a second
      # message id: `origin` is the only place a reply says where it came from.
      response.origin.response_id.should eq("resp_123")
      response.origin.response_model.should eq("gpt-5.4")
      response.origin.provider.should eq("openai")
      response.finish_reason.not_nil!.kind.stop?.should be_true
      response.text.should eq("done")
    end

    it "upgrades a completed Responses function call to a tool-call terminal" do
      response = terminal_response(%({
        "id":"resp_123","object":"response","created_at":0,"status":"completed","model":"gpt-5.4","tools":[],
        "output":[{"type":"function_call","id":"fc_1","call_id":"call_1","name":"get_weather",
                    "arguments":"{\\"city\\":\\"London\\"}","status":"completed"}]
      }))

      response.finish_reason.not_nil!.kind.tool_calls?.should be_true
      response.tool_calls.first.id.wire.should eq("call_1")
    end

    it "normalizes incomplete reasons without losing a partial response" do
      response = terminal_response(%({
        "id":"resp_123", "object":"response", "created_at":0,
        "status":"incomplete", "incomplete_details":{"reason":"max_output_tokens"},
        "model":"gpt-5.4", "tools":[],
        "output":[{
          "type":"message", "id":"msg_456", "status":"incomplete", "role":"assistant",
          "content":[{"type":"output_text", "annotations":[], "text":"half an answer"}]
        }]
      }))

      response.text.should eq("half an answer")
      response.finish_reason.not_nil!.kind.length?.should be_true
    end

    it "preserves provider-added terminal status spellings" do
      response = terminal_response(%({
        "id":"resp_throttled", "object":"response", "created_at":0,
        "status":"throttled", "model":"gpt-5.4", "tools":[],
        "output":[{"type":"message", "id":"msg_throttled", "status":"throttled", "role":"assistant",
                   "content":[{"type":"output_text", "annotations":[], "text":"wait"}]}]
      }))

      response.finish_reason.not_nil!.to_wire.should eq("throttled")
    end

    it "states a contentless truncated turn's length diagnosis" do
      response = terminal_response(%({
        "id":"resp_truncated", "object":"response", "created_at":0,
        "status":"incomplete", "incomplete_details":{"reason":"max_output_tokens"},
        "model":"gpt-5.4", "tools":[], "output":[]
      }))

      response.choice.should be_empty
      response.finish_reason.not_nil!.kind.length?.should be_true
    end

    it "keeps usage when an unknown hosted output accompanies an assistant message" do
      response = terminal_response(%({
        "id":"resp_123", "object":"response", "created_at":0,
        "status":"completed", "model":"gpt-5.4", "tools":[],
        "output":[
          {"type":"web_search_call", "id":"ws_001", "status":"completed"},
          {"type":"message", "id":"msg_1", "status":"completed", "role":"assistant",
           "content":[{"type":"output_text", "annotations":[], "text":"hi"}]}
        ],
        "usage":{"input_tokens":100,"input_tokens_details":{"cached_tokens":25},
                  "output_tokens":50,"output_tokens_details":{"reasoning_tokens":15},"total_tokens":150}
      }))

      response.usage.total_tokens.should eq(150)
      response.usage.cached_input_tokens.should eq(25)
      response.usage.reasoning_tokens.should eq(15)
    end
  end
end
