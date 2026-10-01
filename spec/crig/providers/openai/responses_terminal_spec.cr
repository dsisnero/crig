require "../../../spec_helper"

module Crig::Providers::OpenAI
  describe CompletionResponsePayload do
    it "normalizes completed response identity, model, and stop status" do
      payload = CompletionResponsePayload.from_json(%({
        "id":"resp_123", "object":"response", "created_at":0,
        "status":"completed", "model":"gpt-5.4", "tools":[],
        "output":[{
          "type":"message", "id":"msg_456", "status":"completed", "role":"assistant",
          "content":[{"type":"output_text", "annotations":[], "text":"done"}]
        }]
      }))

      response = payload.to_completion_response
      response.message_id.should eq("msg_456")
      response.response_id.should eq("resp_123")
      response.model.should eq("gpt-5.4")
      response.finish_reason.not_nil!.kind.stop?.should be_true
    end

    it "uses the supplied provider name for OpenAI-compatible Responses payloads" do
      payload = CompletionResponsePayload.from_json(%({
        "id":"resp_123","object":"response","created_at":0,"status":"completed","model":"gpt-5.4","tools":[],
        "output":[{"type":"message","id":"msg_456","status":"completed","role":"assistant",
                    "content":[{"type":"output_text","annotations":[],"text":"done"}]}]
      }))

      response = payload.to_completion_response("chatgpt")
      response.provider.should eq("chatgpt")
      response.message_id.should eq("msg_456")
      response.response_id.should eq("resp_123")
    end

    it "upgrades a completed Responses function call to a tool-call terminal" do
      payload = CompletionResponsePayload.from_json(%({
        "id":"resp_123","object":"response","created_at":0,"status":"completed","model":"gpt-5.4","tools":[],
        "output":[{"type":"function_call","id":"fc_1","call_id":"call_1","name":"get_weather",
                    "arguments":"{\\"city\\":\\"London\\"}","status":"completed"}]
      }))

      response = payload.to_completion_response
      response.finish_reason.not_nil!.kind.tool_calls?.should be_true
    end

    it "normalizes incomplete reasons without losing a partial response" do
      payload = CompletionResponsePayload.from_json(%({
        "id":"resp_123", "object":"response", "created_at":0,
        "status":"incomplete", "incomplete_details":{"reason":"max_output_tokens"},
        "model":"gpt-5.4", "tools":[],
        "output":[{
          "type":"message", "id":"msg_456", "status":"incomplete", "role":"assistant",
          "content":[{"type":"output_text", "annotations":[], "text":"half an answer"}]
        }]
      }))

      response = payload.to_completion_response
      response.choice.first.text.not_nil!.text.should eq("half an answer")
      response.finish_reason.not_nil!.kind.length?.should be_true
    end

    it "preserves documented and provider-added terminal status spellings" do
      failed = CompletionResponsePayload.from_json(%({
        "id":"resp_failed", "object":"response", "created_at":0,
        "status":"failed", "model":"gpt-5.4", "tools":[],
        "output":[{"type":"message", "id":"msg_failed", "status":"failed", "role":"assistant",
                   "content":[{"type":"output_text", "annotations":[], "text":"failed"}]}]
      })).to_completion_response
      failed.finish_reason.not_nil!.to_wire.should eq("failed")

      provider_added_payload = CompletionResponsePayload.from_json(%({
        "id":"resp_throttled", "object":"response", "created_at":0,
        "status":"throttled", "model":"gpt-5.4", "tools":[],
        "output":[{"type":"message", "id":"msg_throttled", "status":"throttled", "role":"assistant",
                   "content":[{"type":"output_text", "annotations":[], "text":"wait"}]}]
      }))
      JSON.parse(provider_added_payload.to_json)["status"].as_s.should eq("throttled")
      provider_added = provider_added_payload.to_completion_response
      provider_added.finish_reason.not_nil!.to_wire.should eq("throttled")
    end

    it "maps content filtering and leaves in-flight turns without a finish reason" do
      OpenAI.finish_reason_for(
        ResponseStatus::Incomplete,
        IncompleteDetailsReason.new("content_filter"),
      ).not_nil!.kind.content_filter?.should be_true
      OpenAI.finish_reason_for(ResponseStatus::Incomplete, nil).not_nil!.to_wire.should eq("incomplete")
      OpenAI.finish_reason_for(ResponseStatus::InProgress, nil).should be_nil
      OpenAI.finish_reason_for(ResponseStatus::Queued, nil).should be_nil
    end

    it "preserves unknown incomplete reasons and terminal statuses verbatim" do
      OpenAI.finish_reason_for(
        ResponseStatus::Incomplete,
        IncompleteDetailsReason.new("MAX_TOOL_CALLS"),
      ).not_nil!.to_wire.should eq("MAX_TOOL_CALLS")
      OpenAI.finish_reason_for(ResponseStatus::Cancelled, nil).not_nil!.to_wire.should eq("cancelled")
      OpenAI.finish_reason_for(ResponseStatus.from_wire("throttled"), nil).not_nil!.to_wire.should eq("throttled")
    end

    it "keeps a contentless truncated turn so its length diagnosis survives" do
      payload = CompletionResponsePayload.from_json(%({
        "id":"resp_truncated", "object":"response", "created_at":0,
        "status":"incomplete", "incomplete_details":{"reason":"max_output_tokens"},
        "model":"gpt-5.4", "tools":[], "output":[]
      }))

      response = payload.to_completion_response
      response.choice.should be_empty
      response.finish_reason.not_nil!.kind.length?.should be_true
    end

    it "rejects a completed response with neither output nor reasoning" do
      payload = CompletionResponsePayload.from_json(%({
        "id":"resp_empty","object":"response","created_at":0,"status":"completed","model":"gpt-5.4","tools":[],"output":[]
      }))

      expect_raises(Crig::Completion::CompletionError, /Response contained no parts/) do
        payload.to_completion_response
      end
    end

    it "keeps usage when an unknown hosted output accompanies an assistant message" do
      payload = CompletionResponsePayload.from_json(%({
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

      response = payload.to_completion_response
      response.usage.total_tokens.should eq(150)
      response.usage.cached_input_tokens.should eq(25)
    end
  end
end
