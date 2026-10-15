require "../../../spec_helper"

# Ported from `providers/openai/completion/tests.rs` (upstream #2532, rig#2354).
private def decode_chat(body : String)
  Crig::Providers::OpenAI::Chat::CompletionResponse.from_json_value(JSON.parse(body))
end

private def truncated_turn
  decode_chat(%({
    "id": "chatcmpl-truncated",
    "object": "chat.completion",
    "created": 0,
    "model": "gpt-4o-mini",
    "choices": [{
      "finish_reason": "length",
      "index": 0,
      "message": {
        "role": "assistant",
        "content": "Acknowledged.",
        "tool_calls": [
          { "type": "function", "id": "call_1", "function": { "name": "page", "arguments": "{\\"team\\":\\"platform\\"}" } },
          { "type": "function", "id": "call_2", "function": { "name": "file_report", "arguments": "{\\"summary\\": " } }
        ]
      }
    }],
    "usage": { "completion_tokens": 24, "prompt_tokens": 372, "total_tokens": 396 }
  }))
end

private def one_call(finish_reason : String, call : String)
  decode_chat(%({
    "choices": [{
      "finish_reason": "#{finish_reason}",
      "index": 0,
      "message": { "role": "assistant", "content": "", "tool_calls": [#{call}] },
      "logprobs": null
    }],
    "created": 0,
    "model": "gpt-4o-mini",
    "object": "chat.completion",
    "usage": { "completion_tokens": 1, "prompt_tokens": 1, "total_tokens": 2 },
    "id": "chatcmpl-tool-call"
  }))
end

describe "OpenAI Chat tool-call truncation (v0.43)" do
  it "keeps the rest of the turn and drops the one unusable call under length" do
    response = truncated_turn
    message = response.choices[0].message

    message.tool_calls.size.should eq(1)
    message.tool_calls[0].function.name.should eq("page")
    message.assistant_content.map(&.text).join.should eq("Acknowledged.")
    response.choices[0].finish_reason.should eq("length")
    response.usage.not_nil!.total_tokens.should eq(396)
    response.id.should eq("chatcmpl-truncated")
  end

  it "keeps a malformed completed tool call loud" do
    expect_raises(Crig::Completion::CompletionError) do
      one_call("tool_calls", %({ "type": "function", "id": "call_1", "function": { "name": "page", "arguments": "{\\"team\\":" } }))
    end
  end

  it "keeps a compound defect loud even beside truncated arguments" do
    expect_raises(Crig::Completion::CompletionError) do
      one_call("length", %({ "type": "not_a_real_tool_type", "id": "call_1", "function": { "name": "page", "arguments": "{\\"team\\":" } }))
    end
  end

  it "drops a call with no argument tokens under length" do
    response = one_call("length", %({ "type": "function", "id": "call_1", "function": { "name": "page", "arguments": "" } }))
    response.choices[0].message.tool_calls.should be_empty
  end

  it "leaves complete payloads alone" do
    response = decode_chat(%({
      "choices": [{
        "finish_reason": "tool_calls",
        "index": 0,
        "message": {
          "role": "assistant",
          "content": "",
          "tool_calls": [
            { "type": "function", "id": "a", "function": { "name": "ping", "arguments": "" } },
            { "type": "function", "id": "b", "function": { "name": "hello", "arguments": { "city": "Paris" } } },
            { "type": "function", "id": "c", "function": { "name": "pong", "arguments": "null" } },
            { "type": "function", "id": "d", "function": { "name": "pang", "arguments": null } }
          ]
        }
      }],
      "created": 0,
      "model": "gpt-4o-mini",
      "object": "chat.completion",
      "usage": { "completion_tokens": 1, "prompt_tokens": 1, "total_tokens": 2 },
      "id": "chatcmpl-complete"
    }))

    calls = response.choices[0].message.tool_calls
    calls.size.should eq(4)
    calls[0].function.arguments.should eq(JSON.parse(%({})))
    calls[1].function.arguments.should eq(JSON.parse(%({"city":"Paris"})))
    calls[2].function.arguments.should eq(JSON::Any.new(nil))
    calls[3].function.arguments.should eq(JSON::Any.new(nil))
  end
end
