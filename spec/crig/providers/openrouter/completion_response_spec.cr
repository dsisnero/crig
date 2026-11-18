require "../../../spec_helper"

# OpenRouter's typed completion reply (upstream
# `providers/openrouter/completion.rs`'s `CompletionResponse`/`Choice`, ported from
# `providers/openrouter/completion/tests.rs`). The decoded document keeps the
# routing metadata, the native finish reason and the raw logprobs beside the
# normalized turn; the finish-reason and reasoning mappings are the same ones the
# shared chat types use.
describe Crig::Providers::OpenRouter::CompletionResponse do
  it "retains raw choice logprobs and routing metadata" do
    response = Crig::Providers::OpenRouter::CompletionResponse.from_json(%({
      "id":"gen-routing","object":"chat.completion","created":1,"model":"openai/gpt-4o-mini",
      "provider":"OpenAI","service_tier":"default",
      "choices":[{"index":0,"finish_reason":"stop","logprobs":{"content":[{"token":"cobalt","logprob":-0.01,"bytes":[99],"top_logprobs":[]}]},"message":{"role":"assistant","content":"ok"}}]
    }))

    response.provider.should eq("OpenAI")
    response.service_tier.should eq("default")
    response.choices.first.logprobs.not_nil!["content"].as_a.first["token"].as_s.should eq("cobalt")
  end

  it "upgrades stop to tool calls when the response contains a tool call" do
    response = Crig::Providers::OpenRouter::CompletionResponse.from_json(%({
      "id":"gen-tool","object":"chat.completion","created":1,"model":"test",
      "choices":[{"index":0,"finish_reason":"stop","message":{"role":"assistant","content":"","tool_calls":[{"id":"call_1","type":"function","function":{"name":"search","arguments":"{}"}}]}}]
    }))

    response.to_completion_response.finish_reason.not_nil!.kind.tool_calls?.should be_true
  end

  it "maps normalized and native finish reasons while preserving unknown values" do
    {
      {"stop", nil, Crig::Completion::FinishReason::Kind::Stop},
      {"length", nil, Crig::Completion::FinishReason::Kind::Length},
      {"tool_calls", nil, Crig::Completion::FinishReason::Kind::ToolCalls},
      {"content_filter", nil, Crig::Completion::FinishReason::Kind::ContentFilter},
      {nil, "completed", Crig::Completion::FinishReason::Kind::Stop},
      {nil, "max_output_tokens", Crig::Completion::FinishReason::Kind::Length},
    }.each do |finish_reason, native_reason, expected|
      response = Crig::Providers::OpenRouter::CompletionResponse.from_json(%({"id":"resp","object":"chat.completion","created":1,"model":"test","choices":[{"index":0,"finish_reason":#{finish_reason.to_json},"native_finish_reason":#{native_reason.to_json},"message":{"role":"assistant","content":"ok"}}]}))
      response.to_completion_response.finish_reason.not_nil!.kind.should eq(expected)
    end

    unknown = Crig::Providers::OpenRouter::CompletionResponse.from_json(%({"id":"resp","object":"chat.completion","created":1,"model":"test","choices":[{"index":0,"finish_reason":"error","message":{"role":"assistant","content":"ok"}}]}))
      .to_completion_response.finish_reason.not_nil!
    unknown.kind.other?.should be_true
    unknown.other.should eq("error")
  end

  it "maps reasoning details back into typed core reasoning content with index ordering" do
    response = Crig::Providers::OpenRouter::CompletionResponse.from_json(%({
      "id":"resp_ordering",
      "object":"chat.completion",
      "created":1,
      "model":"openrouter/test-model",
      "choices":[{
        "index":0,
        "finish_reason":"stop",
        "message":{
          "role":"assistant",
          "content":"hello",
          "reasoning":null,
          "reasoning_details":[
            {"type":"reasoning.summary","id":"rs_order","index":1,"summary":"second"},
            {"type":"reasoning.summary","id":"rs_order","index":0,"summary":"first"}
          ]
        }
      }]
    }))

    converted = response.to_completion_response
    reasoning = converted.choice.to_a.find(&.kind.reasoning?).not_nil!.reasoning.not_nil!
    reasoning.id.should eq("rs_order")
    reasoning.content.map(&.summary).compact.should eq(["first", "second"])
  end

  it "deserializes gemini flash responses" do
    response = Crig::Providers::OpenRouter::CompletionResponse.from_json(%({
      "id":"gen-AAAAAAAAAA-AAAAAAAAAAAAAAAAAAAA",
      "provider":"Google",
      "model":"google/gemini-2.5-flash",
      "object":"chat.completion",
      "created":1765971703,
      "choices":[{
        "finish_reason":"stop",
        "native_finish_reason":"STOP",
        "index":0,
        "message":{"role":"assistant","content":"CONTENT","refusal":null,"reasoning":null}
      }],
      "usage":{"prompt_tokens":669,"completion_tokens":5,"total_tokens":674}
    }))

    response.id.should eq("gen-AAAAAAAAAA-AAAAAAAAAAAAAAAAAAAA")
    response.model.should eq("google/gemini-2.5-flash")
    response.choices.size.should eq(1)
    response.choices.first.finish_reason.should eq("stop")
  end

  it "matches the rust reasoning detail conversion coverage" do
    response = Crig::Providers::OpenRouter::CompletionResponse.from_json(%({
      "id":"resp_123",
      "object":"chat.completion",
      "created":1,
      "model":"openrouter/test-model",
      "choices":[{
        "index":0,
        "finish_reason":"stop",
        "message":{
          "role":"assistant",
          "content":"hello",
          "reasoning":null,
          "reasoning_details":[
            {"type":"reasoning.summary","id":"rs_1","summary":"s1"},
            {"type":"reasoning.text","id":"rs_1","text":"t1","signature":"sig_1"},
            {"type":"reasoning.encrypted","id":"rs_1","data":"enc_1"}
          ]
        }
      }]
    }))
    converted = response.to_completion_response
    reasoning = converted.choice.to_a.find(&.kind.reasoning?).not_nil!.reasoning.not_nil!
    reasoning.id.should eq("rs_1")
    reasoning.content.size.should eq(3)

    multi = Crig::Providers::OpenRouter::CompletionResponse.from_json(%({
      "id":"resp_multi",
      "object":"chat.completion",
      "created":1,
      "model":"openrouter/test-model",
      "choices":[{
        "index":0,
        "finish_reason":"stop",
        "message":{
          "role":"assistant",
          "content":"hello",
          "reasoning":null,
          "reasoning_details":[
            {"type":"reasoning.summary","id":"rs_1","summary":"one"},
            {"type":"reasoning.summary","id":"rs_2","summary":"two"}
          ]
        }
      }]
    })).to_completion_response
    reasoning_items = multi.choice.to_a.select(&.kind.reasoning?).map(&.reasoning.not_nil!)
    reasoning_items.map(&.id).should eq(["rs_1", "rs_2"])
    reasoning_items.map { |item| item.content.first.summary.not_nil! }.should eq(["one", "two"])
  end
end
