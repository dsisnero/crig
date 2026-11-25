require "../../../../../spec_helper"
require "../../../../../support/chat_wire"

# The `chat.completion` body a stream of `chat.completion.chunk`s adds up to
# (upstream `providers/openai/wire/chat/document.rs`), for every Chat dialect.
# The recorded pairs are checked whole in `test_utils/raw_parity` (Phase 5's
# next item); these cells cover the folding rules one at a time.
private alias ChatDialects = Crig::Providers::OpenAI::Wire::Dialects
private alias ChatRouted = Crig::Wire::Document::Reassemble(Crig::HttpClient::WireFrame)

# The reassembler a dialect's wire names for its replies.
private def chat_document(dialect : Crig::Providers::OpenAI::Wire::Dialect) : ChatRouted
  Crig::Providers::OpenAI::OpenAIConfig.with_key(dialect, "key").chat("model").reassembler
end

# The document `frames` rebuild, each one event's data.
private def chat_rebuilt(
  dialect : Crig::Providers::OpenAI::Wire::Dialect,
  frames : Array(JSON::Any),
) : JSON::Any
  document = chat_document(dialect)
  frames.each do |frame|
    # A bare string is its own data; anything else is stated as JSON.
    document.absorb(Crig::HttpClient::WireFrame.text(frame.as_s? || frame.to_json))
  end
  document.finish
end

# A chunk of reply `chatcmpl-1` whose one choice carries `delta`, with `extra`
# choice fields.
private def chat_chunk(delta : JSON::Any, extra : JSON::Any = JSON.parse("{}")) : JSON::Any
  choice = {"index" => JSON::Any.new(0_i64), "delta" => delta}
  extra.as_h?.try(&.each { |key, value| choice[key] = value })
  JSON::Any.new({
    "id"      => JSON::Any.new("chatcmpl-1"),
    "object"  => JSON::Any.new("chat.completion.chunk"),
    "created" => JSON::Any.new(1_i64),
    "model"   => JSON::Any.new("model"),
    "choices" => JSON::Any.new([JSON::Any.new(choice)]),
  })
end

# The calls the message of `frames` rebuilds, each a chunk's `tool_calls`.
private def chat_rebuilt_calls(frames : Array(JSON::Any)) : JSON::Any
  chunks = frames.map do |calls|
    chat_chunk(JSON.parse(%({"tool_calls":#{calls.to_json}})))
  end
  chat_rebuilt(ChatDialects::OPENAI, chunks)["choices"][0]["message"]["tool_calls"]
end

# A whole function-call fragment.
private def chat_call(index : Int64?, id : String, name : String, arguments : String) : JSON::Any
  fields = {
    "id"       => JSON::Any.new(id),
    "type"     => JSON::Any.new("function"),
    "function" => JSON.parse(
      %({"name":#{name.to_json},"arguments":#{arguments.to_json}})),
  } of String => JSON::Any
  fields["index"] = JSON::Any.new(index) if index
  JSON::Any.new(fields)
end

describe Crig::Providers::OpenAI::Wire::Chat::ChatDocument do
  it "appends text and keeps the last value of every envelope field" do
    first = chat_chunk(JSON.parse(%({"role":"assistant","content":""})))
    first.as_h["obfuscation"] = JSON::Any.new("pad")
    first.as_h["system_fingerprint"] = JSON::Any.new(nil)
    last = chat_chunk(
      JSON.parse(%({"content":"ng"})),
      JSON.parse(%({"finish_reason":"stop"})),
    )
    last.as_h["system_fingerprint"] = JSON::Any.new("fp_1")
    last.as_h["p"] = JSON::Any.new("abcdef")
    usage = JSON.parse(<<-JSON)
      {"id":"chatcmpl-1","object":"chat.completion.chunk","choices":[],
       "usage":{"prompt_tokens":3,"completion_tokens":2,"total_tokens":5},
       "obfuscation":"pad"}
      JSON

    document = chat_rebuilt(ChatDialects::OPENAI, [
      first,
      chat_chunk(
        JSON.parse(%({"content":"po"})),
        JSON.parse(%({"finish_reason":null})),
      ),
      last,
      usage,
      JSON.parse(%("[DONE]")),
    ])

    document.should eq(JSON.parse(<<-JSON))
      {"id":"chatcmpl-1","object":"chat.completion","created":1,"model":"model",
       "choices":[{"index":0,"message":{"role":"assistant","content":"pong"},
                   "finish_reason":"stop"}],
       "system_fingerprint":"fp_1",
       "usage":{"prompt_tokens":3,"completion_tokens":2,"total_tokens":5}}
      JSON
  end

  it "merges tool calls by index and closes them as the unary body states them" do
    opened = ->(index : Int64, id : String, name : String) do
      JSON.parse(
        %({"index":#{index},"id":"#{id}","type":"function",) +
        %("function":{"name":"#{name}","arguments":""}}))
    end
    more = ->(index : Int64, arguments : String) do
      JSON.parse(%({"index":#{index},"function":{"arguments":#{arguments.to_json}}}))
    end

    document = chat_rebuilt(ChatDialects::OPENAI, [
      chat_chunk(JSON.parse(
        %({"role":"assistant","content":null,"tool_calls":[#{opened.call(0_i64, "call_a", "ping").to_json}]}))),
      chat_chunk(JSON.parse(
        %({"tool_calls":[#{more.call(0_i64, %({"x":)).to_json}]}))),
      chat_chunk(JSON.parse(
        %({"tool_calls":[#{opened.call(1_i64, "call_b", "pong").to_json}]}))),
      chat_chunk(JSON.parse(
        %({"tool_calls":[#{more.call(0_i64, "1}").to_json},#{more.call(1_i64, "{}").to_json}]}))),
      chat_chunk(JSON.parse("{}"), JSON.parse(%({"finish_reason":"tool_calls"}))),
    ])

    document["choices"][0]["message"].should eq(JSON.parse(<<-JSON))
      {"role":"assistant","content":null,
       "tool_calls":[
         {"id":"call_a","type":"function","function":{"name":"ping","arguments":"{\\"x\\":1}"}},
         {"id":"call_b","type":"function","function":{"name":"pong","arguments":"{}"}}]}
      JSON
    document["choices"][0]["finish_reason"].as_s.should eq("tool_calls")
  end

  # A held index whose call is already whole gives way to a new id.
  it "starts a new call when a new id arrives under a whole call's index" do
    calls = chat_rebuilt_calls([
      JSON.parse(%([#{chat_call(0_i64, "c3", "weather", %({"city":"Oslo"})).to_json}])),
      JSON.parse(%([#{chat_call(0_i64, "d4", "weather", %({"city":"Bern"})).to_json}])),
    ])

    calls.should eq(JSON.parse(<<-JSON))
      [{"id":"c3","type":"function","function":{"name":"weather","arguments":"{\\"city\\":\\"Oslo\\"}"}},
       {"id":"d4","type":"function","function":{"name":"weather","arguments":"{\\"city\\":\\"Bern\\"}"}}]
      JSON
  end

  # Some providers (GLM) send a fresh id, and no name, with every chunk of one
  # call: its arguments are incomplete, so the call continues.
  it "continues a call whose arguments are incomplete under a new id" do
    continued = JSON::Any.new({
      "index"    => JSON::Any.new(0_i64),
      "id"       => JSON::Any.new("b"),
      "function" => JSON::Any.new({"arguments" => JSON::Any.new(%("Oslo"}))}),
    })
    calls = chat_rebuilt_calls([
      JSON.parse(%([#{chat_call(0_i64, "a", "weather", %({"city":)).to_json}])),
      JSON::Any.new([continued]),
    ])

    calls.should eq(JSON.parse(
      %([#{chat_call(nil, "b", "weather", %({"city":"Oslo"})).to_json}])))
  end

  it "starts a new call for an index-less fragment with a new id" do
    continued = JSON::Any.new({
      "function" => JSON::Any.new({"arguments" => JSON::Any.new(%("Paris"}))}),
    })
    restated = JSON::Any.new({
      "id"       => JSON::Any.new("a1"),
      "function" => JSON::Any.new({"arguments" => JSON::Any.new("")}),
    })
    calls = chat_rebuilt_calls([
      JSON.parse(%([#{chat_call(nil, "a1", "weather", %({"city":)).to_json}])),
      JSON::Any.new([continued]),
      JSON.parse(%([#{chat_call(nil, "b2", "weather", %({"city":"Rome"})).to_json}])),
      JSON::Any.new([restated]),
    ])

    calls.should eq(JSON.parse(<<-JSON))
      [{"id":"a1","type":"function","function":{"name":"weather","arguments":"{\\"city\\":\\"Paris\\"}"}},
       {"id":"b2","type":"function","function":{"name":"weather","arguments":"{\\"city\\":\\"Rome\\"}"}}]
      JSON
  end

  # A fragment that states no id and no call of its own starts a call after a
  # whole one.
  it "starts a call for an index-less fragment with no id after a whole one" do
    calls = chat_rebuilt_calls([
      JSON.parse(%([{"type":"function","function":{"name":"weather","arguments":"{}"}}])),
      JSON.parse(%([{"type":"function","function":{"name":"time","arguments":"{}"}}])),
    ])

    calls.should eq(JSON.parse(<<-JSON))
      [{"type":"function","function":{"name":"weather","arguments":"{}"}},
       {"type":"function","function":{"name":"time","arguments":"{}"}}]
      JSON
  end

  it "keeps every choice by its index" do
    second = ->(delta : JSON::Any, extra : JSON::Any) do
      frame = chat_chunk(delta, extra)
      frame.as_h["choices"].as_a[0].as_h["index"] = JSON::Any.new(1_i64)
      frame
    end

    document = chat_rebuilt(ChatDialects::OPENAI, [
      chat_chunk(JSON.parse(%({"content":"a"}))),
      second.call(JSON.parse(%({"content":"b"})), JSON.parse("{}")),
      second.call(JSON.parse(%({"content":"b"})), JSON.parse(%({"finish_reason":"stop"}))),
      chat_chunk(JSON.parse(%({"content":"a"})), JSON.parse(%({"finish_reason":"length"}))),
    ])

    document["choices"].should eq(JSON.parse(<<-JSON))
      [{"index":0,"message":{"content":"aa"},"finish_reason":"length"},
       {"index":1,"message":{"content":"bb"},"finish_reason":"stop"}]
      JSON
  end

  it "appends reasoning text and merges reasoning details as the decoder does" do
    detail = ->(text : String, signature : JSON::Any) do
      JSON.parse(<<-JSON)
        [{"type":"reasoning.text","index":0,"format":"anthropic-claude-v1",
          "text":#{text.to_json},"signature":#{signature.to_json}}]
        JSON
    end

    first = JSON.parse(<<-JSON)
      {"role":"assistant","content":"","reasoning":"Think",
       "reasoning_details":#{detail.call("Think", JSON::Any.new(nil)).to_json}}
      JSON
    second = JSON.parse(<<-JSON)
      {"content":"","reasoning":"ing.",
       "reasoning_details":#{detail.call("ing.", JSON::Any.new("sig")).to_json}}
      JSON
    document = chat_rebuilt(ChatDialects::OPENROUTER, [
      chat_chunk(first),
      chat_chunk(second),
      chat_chunk(
        JSON.parse(%({"content":"pong"})),
        JSON.parse(%({"finish_reason":"stop","native_finish_reason":"end_turn"})),
      ),
    ])
    document["choices"][0].should eq(JSON.parse(<<-JSON))
      {"index":0,
       "message":{"role":"assistant","content":"pong","reasoning":"Thinking.",
         "reasoning_details":[{"type":"reasoning.text","index":0,
           "format":"anthropic-claude-v1","text":"Thinking.","signature":"sig"}]},
       "finish_reason":"stop","native_finish_reason":"end_turn"}
      JSON
  end

  it "appends logprobs, annotations and audio" do
    token = ->(text : String) do
      JSON.parse(%({"token":#{text.to_json},"logprob":-0.1,"top_logprobs":[]}))
    end
    citation = ->(url : String) do
      JSON.parse(<<-JSON)
        {"type":"url_citation","url_citation":{"url":"#{url}","title":"t",
         "start_index":0,"end_index":1}}
        JSON
    end

    first = JSON.parse(
      %({"content":"a","audio":{"id":"audio_1","data":"AA","transcript":"a"}}))
    first_logprobs = JSON.parse(
      %({"logprobs":{"content":[#{token.call("a").to_json}],"refusal":null}}))
    second = JSON.parse(<<-JSON)
      {"content":"b","annotations":[#{citation.call("https://a").to_json}],
       "audio":{"data":"BB","transcript":"b","expires_at":9}}
      JSON
    third = JSON.parse(
      %({"annotations":[#{citation.call("https://b").to_json}]}))

    document = chat_rebuilt(ChatDialects::OPENAI, [
      chat_chunk(first, first_logprobs),
      chat_chunk(second, JSON.parse(%({"logprobs":{"content":[#{token.call("b").to_json}]}}))),
      chat_chunk(third, JSON.parse(%({"logprobs":null,"finish_reason":"stop"}))),
    ])

    document["choices"][0]["message"].should eq(JSON.parse(<<-JSON))
      {"content":"ab",
       "audio":{"id":"audio_1","data":"AABB","transcript":"ab","expires_at":9},
       "annotations":[#{citation.call("https://a").to_json},#{citation.call("https://b").to_json}]}
      JSON
    document["choices"][0]["logprobs"].should eq(JSON.parse(<<-JSON))
      {"content":[#{token.call("a").to_json},#{token.call("b").to_json}],"refusal":null}
      JSON
  end

  it "keeps a whole frame as sent" do
    whole = JSON.parse(<<-JSON)
      {"id":"chatcmpl-1","object":"chat.completion",
       "choices":[{"index":0,"finish_reason":"tool_calls","message":{
         "role":"assistant","content":"",
         "tool_calls":[{"id":"call_a","type":"function",
           "function":{"name":"ping","arguments":"{}"}}]}}]}
      JSON

    chat_rebuilt(ChatDialects::OPENAI, [whole, JSON.parse(%("[DONE]"))]).should eq(whole)
  end

  # Perplexity streams the message so far beside each delta: the choice is kept
  # as its last chunk sent it, as its unary body states it.
  it "keeps a choice that carries its message beside its delta as sent" do
    choice = ->(delta : String, message : String, finish : JSON::Any) do
      JSON.parse(<<-JSON)
        {"index":0,"delta":{"role":"assistant","content":#{delta.to_json}},
         "message":{"role":"assistant","content":#{message.to_json}},
         "finish_reason":#{finish.to_json}}
        JSON
    end
    frame = ->(fields : JSON::Any, object : String) do
      JSON.parse(%({"id":"1","object":"#{object}","model":"sonar","choices":[#{fields.to_json}]}))
    end

    document = chat_rebuilt(ChatDialects::PERPLEXITY, [
      frame.call(choice.call("po", "po", JSON::Any.new(nil)), "chat.completion.chunk"),
      frame.call(choice.call("ng", "pong", JSON::Any.new(nil)), "chat.completion.chunk"),
      frame.call(choice.call("", "pong", JSON::Any.new("stop")), "chat.completion.done"),
    ])

    document.should eq(JSON.parse(<<-JSON))
      {"id":"1","object":"chat.completion","model":"sonar",
       "choices":[{"index":0,"delta":{"role":"assistant","content":""},
         "message":{"role":"assistant","content":"pong"},"finish_reason":"stop"}]}
      JSON
  end

  it "has no document for a bare string or a stream of nothing" do
    chat_rebuilt(ChatDialects::MIRA, [JSON::Any.new("the whole answer")])
      .should eq(JSON.parse("null"))
    chat_rebuilt(ChatDialects::OPENAI, [JSON.parse(%("[DONE]"))]).should eq(JSON.parse("null"))
    chat_rebuilt(ChatDialects::OPENAI, [JSON::Any.new("not json")]).should eq(JSON.parse("null"))
  end

  # The in-band error envelope is the decoder's failure, not part of the
  # document: the reply's `raw` is what arrived before it.
  it "leaves an in-band error out of the document" do
    document = chat_rebuilt(ChatDialects::OPENROUTER, [
      chat_chunk(JSON.parse(%({"content":"po"}))),
      JSON.parse(%({"error":{"code":502,"message":"upstream died"}})),
    ])

    document["choices"][0]["message"]["content"].as_s.should eq("po")
    document["choices"][0]["finish_reason"]?.should be_nil
    document["error"]?.should be_nil
  end

  # DeepSeek streams its reasoning as `reasoning_content` and its cache
  # counters inside the last chunk's `usage`, where its unary body has them.
  it "lands deepseek's reasoning and cache counters where the unary body has them" do
    usage = JSON.parse(<<-JSON)
      {"prompt_tokens":10,"completion_tokens":4,"total_tokens":14,
       "prompt_cache_hit_tokens":8,"prompt_cache_miss_tokens":2,
       "completion_tokens_details":{"reasoning_tokens":3}}
      JSON
    last = chat_chunk(JSON.parse(%({"content":""})), JSON.parse(%({"finish_reason":"stop"})))
    last.as_h["usage"] = usage

    document = chat_rebuilt(ChatDialects::DEEPSEEK, [
      chat_chunk(
        JSON.parse(%({"role":"assistant","content":null,"reasoning_content":"Hm"})),
        JSON.parse(%({"logprobs":null,"finish_reason":null})),
      ),
      chat_chunk(JSON.parse(%({"content":null,"reasoning_content":"m."}))),
      chat_chunk(JSON.parse(%({"content":"pong","reasoning_content":null}))),
      last,
    ])

    document["choices"][0]["message"].should eq(JSON.parse(
      %({"role":"assistant","content":"pong","reasoning_content":"Hmm."})))
    document["choices"][0]["logprobs"].should eq(JSON.parse("null"))
    document["usage"].should eq(usage)
  end

  # The streamed reply's `raw` is the `chat.completion` body a unary reply's
  # bytes are.
  it "streams the body a unary reply states" do
    body = JSON.parse(<<-JSON)
      {"id":"chatcmpl-1","object":"chat.completion","created":1,"model":"gpt-4.1-nano",
       "choices":[{"index":0,"message":{"role":"assistant","content":"pong"},
                   "finish_reason":"stop"}],
       "usage":{"prompt_tokens":3,"completion_tokens":1,"total_tokens":4}}
      JSON
    frames = [
      %({"id":"chatcmpl-1","object":"chat.completion.chunk","created":1,"model":"gpt-4.1-nano","choices":[{"index":0,"delta":{"role":"assistant"}}]}),
      %({"id":"chatcmpl-1","object":"chat.completion.chunk","created":1,"model":"gpt-4.1-nano","choices":[{"index":0,"delta":{"content":"po"}}]}),
      %({"id":"chatcmpl-1","object":"chat.completion.chunk","created":1,"model":"gpt-4.1-nano","choices":[{"index":0,"delta":{"content":"ng"},"finish_reason":"stop"}]}),
      %({"id":"chatcmpl-1","object":"chat.completion.chunk","created":1,"model":"gpt-4.1-nano","choices":[],"usage":{"prompt_tokens":3,"completion_tokens":1,"total_tokens":4}}),
      "[DONE]",
    ]
    wire = chat_wire_config.chat("gpt-4.1-nano")
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("hi")],
    )
    buffered = Crig::Driver::Model.new(
      wire,
      WireSpecLocalTransport.new([Crig::HttpClient::WireFrame.text(body.to_json)], document: body),
    ).call(request)
    stream = Crig::Driver::Model.new(
      wire,
      WireSpecStreamTransport.new(frames.map { |frame| Crig::HttpClient::WireFrame.text(frame) }),
    ).stream(request)
    while stream.next_item
    end
    streamed = stream.finish

    streamed.raw_response.should eq(buffered.raw_response)
    streamed.raw_response.should eq(body)
  end
end
