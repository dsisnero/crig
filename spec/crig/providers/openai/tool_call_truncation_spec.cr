require "../../../spec_helper"

# Ported from `providers/openai/completion/tests.rs` (upstream #2532, rig#2354):
# a truncated turn keeps the rest of its output and drops only the unusable
# call, while a malformed call on a completed turn stays loud.
private def decode_chat(body : String)
  chat_unary(body)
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
  it "keeps every call the turn sent, marking the cut one's arguments invalid" do
    response = truncated_turn
    calls = chat_calls(response)

    # A unary reply is decoded as the model sent it: the cut call keeps what
    # could be read, and its exact source is kept as invalid arguments so no
    # encoder can silently send a half object.
    calls.size.should eq(2)
    calls[0].function.name.should eq("page")
    calls[1].function.name.should eq("file_report")
    calls[1].function.arguments.should eq(JSON.parse("{}"))
    calls[1].function.invalid_arguments.should eq(%({"summary": ))
    response.text.should eq("Acknowledged.")
    response.finish_reason.not_nil!.kind.length?.should be_true
    response.usage.total_tokens.should eq(396)
    response.origin.response_id.should eq("chatcmpl-truncated")
  end

  it "keeps a malformed call's exact source as invalid arguments" do
    response = one_call("tool_calls", %q({ "type": "function", "id": "call_1", "function": { "name": "page", "arguments": "{\"team\":" } }))
    call = chat_calls(response).first
    call.function.arguments.should eq(JSON.parse("{}"))
    call.function.invalid_arguments.should eq(%({"team":))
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

    calls = chat_calls(response)
    calls.size.should eq(4)
    calls[0].function.arguments.should eq(JSON.parse(%({})))
    calls[1].function.arguments.should eq(JSON.parse(%({"city":"Paris"})))
    calls[2].function.arguments.should eq(JSON.parse(%({})))
    calls[3].function.arguments.should eq(JSON.parse(%({})))
  end
end
