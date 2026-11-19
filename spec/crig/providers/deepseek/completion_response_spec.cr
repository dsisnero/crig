require "../../../spec_helper"

# DeepSeek's typed reply (upstream `providers/deepseek.rs::CompletionResponse`):
# the reply's identity and metadata are read with it, and a choice whose tool
# call an output-length finish cut off drops that call while the rest of the
# turn — its content, its id and its model — survives
# (`deserialize_choices_dropping_incomplete_tool_calls`).
private alias DeepSeekReply = Crig::Providers::DeepSeek::CompletionResponse

# A complete reply: one assistant message with a whole call.
private DEEPSEEK_COMPLETE_REPLY = %({"id":"reply-1","model":"deepseek-chat","object":"chat.completion","system_fingerprint":"fp_1","choices":[{"index":0,"message":{"role":"assistant","content":"Adding them.","tool_calls":[{"id":"call_1","index":0,"type":"function","function":{"name":"add","arguments":"{\\"a\\":1}"}}]},"logprobs":null,"finish_reason":"tool_calls"}],"usage":{"completion_tokens":4,"prompt_tokens":10,"prompt_cache_hit_tokens":6,"prompt_cache_miss_tokens":4,"total_tokens":14}})

# The same turn cut off by the output budget: the call's arguments never close.
private DEEPSEEK_TRUNCATED_REPLY = %({"id":"reply-2","model":"deepseek-chat","object":"chat.completion","system_fingerprint":"fp_1","choices":[{"index":0,"message":{"role":"assistant","content":"Adding them.","tool_calls":[{"id":"call_1","index":0,"type":"function","function":{"name":"add","arguments":"{\\"a\\":"}}]},"logprobs":null,"finish_reason":"length"}],"usage":{"completion_tokens":4,"prompt_tokens":10,"prompt_cache_hit_tokens":6,"prompt_cache_miss_tokens":4,"total_tokens":14}})

describe "DeepSeek's typed reply" do
  it "reads the reply's identity and metadata with its choices" do
    reply = DeepSeekReply.from_json_value(JSON.parse(DEEPSEEK_COMPLETE_REPLY))

    reply.id.should eq("reply-1")
    reply.model.should eq("deepseek-chat")
    reply.object.should eq("chat.completion")
    reply.system_fingerprint.should eq("fp_1")
    reply.choices.size.should eq(1)
    reply.usage.total_tokens.should eq(14)

    normalized = reply.to_crig_response
    normalized.response_id.should eq("reply-1")
    normalized.model.should eq("deepseek-chat")
  end

  it "keeps a whole tool call" do
    reply = DeepSeekReply.from_json_value(JSON.parse(DEEPSEEK_COMPLETE_REPLY))

    calls = reply.choices.first.message.tool_calls
    calls.size.should eq(1)
    calls.first.id.should eq("call_1")
    calls.first.function.name.should eq("add")
    calls.first.function.arguments.should eq(JSON.parse(%({"a":1})))
  end

  # upstream `deserialize_choices_dropping_incomplete_tool_calls`: a `length`
  # finish means the call was cut off, so it is dropped and the turn's content,
  # id and model survive.
  it "drops a tool call cut off by the output budget" do
    reply = DeepSeekReply.from_json_value(JSON.parse(DEEPSEEK_TRUNCATED_REPLY))

    reply.choices.first.message.tool_calls.should be_empty
    reply.choices.first.message.content.should eq("Adding them.")
    reply.id.should eq("reply-2")

    normalized = reply.to_crig_response
    normalized.response_id.should eq("reply-2")
    normalized.choice.first.as(Crig::Completion::AssistantContent).text.not_nil!.text.should eq("Adding them.")
  end

  # The drop is only for a cut-off turn: a finished reply with unparseable
  # arguments is a broken reply, not a truncated one.
  it "refuses a finished reply whose call arguments do not parse" do
    body = DEEPSEEK_TRUNCATED_REPLY.sub(%("finish_reason":"length"), %("finish_reason":"tool_calls"))

    expect_raises(Exception) do
      DeepSeekReply.from_json_value(JSON.parse(body))
    end
  end
end
