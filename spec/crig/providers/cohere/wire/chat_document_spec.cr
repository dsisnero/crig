require "../../../../spec_helper"

# The native Cohere chat reply a stream of events adds up to (upstream
# `providers/cohere/streaming/document.rs`'s `ChatResponse`): a streamed reply's
# `raw` is the body a unary call returns, so the two paths of one turn record the
# same document.
private alias ChatDocument = Crig::Providers::Cohere::Wire::ChatDocument

private alias ChatWire = Crig::Providers::Cohere::Wire::Chat

private def cohere_frame(event : JSON::Any) : Crig::HttpClient::WireFrame
  Crig::HttpClient::WireFrame.text(event.to_json)
end

private def cohere_rebuilt(events : Array(JSON::Any)) : JSON::Any
  document = ChatDocument.new
  events.each { |event| document.absorb(cohere_frame(event)) }
  document.finish
end

private def cohere_usage : JSON::Any
  JSON.parse(
    %({"billed_units":{"input_tokens":56,"output_tokens":20},
       "tokens":{"input_tokens":1706,"output_tokens":43,"reasoning_tokens":7},
       "cached_tokens":112}))
end

# A whole reply: `message` ending on `finish`.
private def cohere_whole(message : JSON::Any, finish : String) : Array(JSON::Any)
  [JSON.parse(
    %({"id":"resp_1","message":#{message.to_json},"finish_reason":"#{finish}",
       "usage":#{cohere_usage.to_json}}))]
end

# A stream of `events` between `message-start` and a `message-end` on `finish`.
private def cohere_stream(events : Array(JSON::Any), finish : String) : Array(JSON::Any)
  start = JSON.parse(
    %({"id":"resp_1","type":"message-start","delta":{"message":{"role":"assistant",
       "content":[],"tool_plan":"","tool_calls":[],"citations":[]}}}))
  finish_event = JSON.parse(
    %({"type":"message-end","delta":{"finish_reason":"#{finish}","usage":#{cohere_usage.to_json}}}))
  [start] + events + [finish_event]
end

private def cohere_event(type : String, fields : String) : JSON::Any
  JSON.parse(%({"type":"#{type}"#{fields.size > 0 ? ",#{fields}" : ""}}))
end

private def cohere_content_start(index : Int64, kind : String) : JSON::Any
  cohere_event("content-start",
    %("index":#{index},"delta":{"message":{"content":{"type":"#{kind}","#{kind}":""}}}))
end

private def cohere_content_delta(index : Int64, key : String, text : String) : JSON::Any
  cohere_event("content-delta",
    %("index":#{index},"delta":{"message":{"content":{"#{key}":#{text.to_json}}}}))
end

private def cohere_content_end(index : Int64) : JSON::Any
  cohere_event("content-end", %("index":#{index}))
end

private def cohere_call_start(index : Int64, id : String, name : String) : JSON::Any
  cohere_event("tool-call-start",
    %("index":#{index},"delta":{"message":{"tool_calls":{"id":"#{id}","type":"function",
       "function":{"name":"#{name}","arguments":""}}}}))
end

private def cohere_call_delta(index : Int64, arguments : String) : JSON::Any
  cohere_event("tool-call-delta",
    %("index":#{index},"delta":{"message":{"tool_calls":{"function":{"arguments":#{arguments.to_json}}}}}))
end

private def cohere_call_end(index : Int64) : JSON::Any
  cohere_event("tool-call-end", %("index":#{index}))
end

private def cohere_plan_delta(text : String) : JSON::Any
  cohere_event("tool-plan-delta", %("delta":{"message":{"tool_plan":#{text.to_json}}}))
end

private def cohere_citation_start(index : Int64, citation : JSON::Any) : JSON::Any
  cohere_event("citation-start",
    %("index":#{index},"delta":{"message":{"citations":#{citation.to_json}}}))
end

private def cohere_citation(start : Int64, stop : Int64, id : String, extra : JSON::Any) : JSON::Any
  fields = JSON.parse(
    %({"start":#{start},"end":#{stop},"text":"cited",
       "sources":[{"type":"document","id":"#{id}","document":{"id":"#{id}","text":"source"}}],
       "type":"TEXT_CONTENT"}))
  object = fields.as_h
  extra.as_h?.try(&.each { |key, value| object[key] = value })
  JSON::Any.new(object)
end

private def cohere_logprob(text : String) : JSON::Any
  JSON.parse(%({"token_ids":[7],"text":#{text.to_json},"logprobs":[-0.5]}))
end

describe Crig::Providers::Cohere::Wire::ChatDocument do
  # A stream rebuilds the chat response a unary call returns: parts with their
  # appended text, the plan, calls with their appended arguments, citations,
  # log probabilities, the finish reason and usage.
  it "rebuilds the unary chat response a stream states" do
    first = cohere_citation(0, 3, "doc-1", JSON.parse(%({"content_index":1})))
    second = cohere_citation(4, 8, "doc-2", JSON.parse(%({"content_index":1})))
    sky_is = cohere_content_delta(1, "text", "Sky is ")
    sky_is.as_h["logprobs"] = cohere_logprob("Sky is ")
    green = cohere_content_delta(1, "text", "green.")
    green.as_h["logprobs"] = cohere_logprob("green.")

    document = cohere_rebuilt(cohere_stream([
      cohere_content_start(0, "thinking"),
      cohere_content_delta(0, "thinking", "I need"),
      cohere_content_delta(0, "thinking", " to look."),
      cohere_content_end(0),
      cohere_content_start(1, "text"),
      sky_is,
      cohere_citation_start(0, first),
      cohere_event("citation-end", %("index":0)),
      green,
      cohere_citation_start(1, second),
      cohere_content_end(1),
      cohere_plan_delta("I will"),
      cohere_plan_delta(" look."),
      cohere_call_start(0, "get_weather_1", "get_weather"),
      cohere_call_delta(0, %({"city")),
      cohere_call_delta(0, %(: "Paris"})),
      cohere_call_end(0),
      cohere_event("debug", %("event":"ignored")),
    ], "TOOL_CALL"))

    document.should eq(JSON.parse(<<-JSON))
      {"id":"resp_1","finish_reason":"TOOL_CALL","usage":#{cohere_usage.to_json},
       "message":{"role":"assistant",
         "content":[{"type":"thinking","thinking":"I need to look."},
                    {"type":"text","text":"Sky is green."}],
         "tool_plan":"I will look.",
         "tool_calls":[{"id":"get_weather_1","type":"function",
           "function":{"name":"get_weather","arguments":"{\\"city\\": \\"Paris\\"}"}}],
         "citations":[#{first.to_json},#{second.to_json}]},
       "logprobs":[#{cohere_logprob("Sky is ").to_json},#{cohere_logprob("green.").to_json}]}
      JSON
  end

  # A whole reply is its own document, and a stream cut short rebuilds what
  # arrived.
  it "keeps a whole reply as its document, and a cut stream as what arrived" do
    reply = cohere_whole(JSON.parse(%({"content":[{"type":"text","text":"hi"}]})), "COMPLETE")
    cohere_rebuilt(reply).should eq(reply.first)

    cut = cohere_stream([
      cohere_content_start(0, "text"),
      cohere_content_delta(0, "text", "par"),
    ], "COMPLETE")
    cut.pop
    cohere_rebuilt(cut).should eq(JSON.parse(<<-JSON))
      {"id":"resp_1","message":{"role":"assistant",
        "content":[{"type":"text","text":"par"}],"tool_calls":[],"citations":[]}}
      JSON
  end

  # A plan-less reply rebuilds no `tool_plan`, as its unary body states none, so
  # the extras read `None` both ways. The skeleton is Cohere's recorded
  # `message-start`.
  it "rebuilds no tool_plan for a reply without one, and the one it states" do
    frames = cohere_stream([
      cohere_content_start(0, "text"),
      cohere_content_delta(0, "text", "hello"),
      cohere_content_end(0),
    ], "COMPLETE")

    streamed = cohere_rebuilt(frames)
    streamed["message"]?.try(&.as_h?.try(&.has_key?("tool_plan"))).should be_false

    unary = JSON.parse(
      %({"id":"resp_1","finish_reason":"COMPLETE","usage":#{cohere_usage.to_json},
         "message":{"role":"assistant","content":[{"type":"text","text":"hello"}]}}))
    extras = ->(raw : JSON::Any) do
      Crig::Providers::Cohere::CohereExtras.from_reply("cohere.chat", raw).tool_plan
    end
    extras.call(streamed).should be_nil
    extras.call(streamed).should eq(extras.call(unary))

    seeded = frames.dup
    start = seeded.first.as_h
    start["delta"].as_h["message"].as_h["tool_plan"] = JSON::Any.new("I will ")
    seeded.insert(1, cohere_plan_delta("look."))
    cohere_rebuilt(seeded)["message"]["tool_plan"].should eq(JSON.parse(%("I will look.")))
  end

  # The fold's rule, which the part, call and citation slots all share: text
  # joins, an object folds into an object, any other non-null value replaces,
  # and a `null` only fills an absent key.
  it "folds a delta onto what the slot already states" do
    document = cohere_rebuilt([
      cohere_content_start(0, "text"),
      cohere_event("content-delta",
        %("index":0,"delta":{"message":{"content":{"text":"One","meta":{"a":1},"flag":true}}})),
      cohere_event("content-delta",
        %("index":0,"delta":{"message":{"content":{"text":" two","meta":{"b":null},"flag":null,"late":7}}})),
    ])

    part = document["message"]["content"][0]
    part["text"].as_s.should eq("One two")
    # A nested object folds key by key, and a `null` fills only an absent key.
    part["meta"]["a"].as_i.should eq(1)
    part["meta"]["b"].raw.should be_nil
    part["flag"].as_bool.should be_true
    part["late"].as_i.should eq(7)
  end

  # A frame's `logprobs` join the reply's, a single value counts as one, and a
  # `null` states none.
  it "collects the log probabilities a frame states" do
    document = cohere_rebuilt([
      cohere_event("content-delta",
        %("index":0,"delta":{"message":{"content":{"text":"a"}}},
           "logprobs":[#{cohere_logprob("a").to_json}])),
      cohere_event("content-delta",
        %("index":0,"delta":{"message":{"content":{"text":"b"}}},"logprobs":#{cohere_logprob("b").to_json})),
      cohere_event("content-delta",
        %("index":0,"delta":{"message":{"content":{"text":"c"}}},"logprobs":null)),
    ])

    document["logprobs"].as_a.map(&.["text"].as_s).should eq(["a", "b"])
  end

  it "records nothing for a stream that states no part" do
    ChatDocument.new.finish.should eq(JSON.parse("null"))
    cohere_rebuilt([cohere_event("debug", %("event":"ignored"))]).should eq(JSON.parse("null"))
  end

  # The wire names it, and a streamed reply's `raw` is the document the wire
  # rebuilds — the turn a buffered call of the same body states. (The skeleton's
  # empty `tool_calls`/`citations` lists are the rebuilt document's, which
  # upstream's own cut-stream expectation carries too; the extras read alike
  # either way, as the plan-less cell above pins.)
  it "is the raw document of a streamed reply" do
    frames = [
      %({"delta":{"message":{"citations":[],"content":[],"role":"assistant","tool_calls":[],"tool_plan":""}},"id":"resp_1","type":"message-start"}),
      %({"delta":{"message":{"content":{"text":"","type":"text"}}},"index":0,"type":"content-start"}),
      %({"delta":{"message":{"content":{"text":"The ocean"}}},"index":0,"type":"content-delta"}),
      %({"delta":{"message":{"content":{"text":","}}},"index":0,"type":"content-delta"}),
      %({"index":0,"type":"content-end"}),
      %({"delta":{"finish_reason":"MAX_TOKENS","usage":{"billed_units":{"input_tokens":11,"output_tokens":3},"tokens":{"input_tokens":506,"output_tokens":4}}},"type":"message-end"}),
      "[DONE]",
    ]
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("Describe the ocean.")])
    wire = Crig::Providers::Cohere::CohereConfig.new("cohere-test-key").completion("command-a-03-2025")
    transport = WireSpecStreamTransport.new(
      frames.map { |payload| Crig::HttpClient::WireFrame.text(payload) },
    )

    stream = Crig::Driver::Model.new(wire, transport).stream(request)
    while stream.next_item
    end
    reply = stream.finish

    reply.choice.first.text.not_nil!.text.should eq("The ocean,")
    reply.response_id.should eq("resp_1")
    reply.raw_response.raw.should_not be_nil
    reply.raw_response.should eq(JSON.parse(<<-JSON))
      {"id":"resp_1","finish_reason":"MAX_TOKENS",
       "usage":{"billed_units":{"input_tokens":11,"output_tokens":3},
                "tokens":{"input_tokens":506,"output_tokens":4}},
       "message":{"role":"assistant","content":[{"type":"text","text":"The ocean,"}],
                  "tool_calls":[],"citations":[]}}
      JSON
  end
end
