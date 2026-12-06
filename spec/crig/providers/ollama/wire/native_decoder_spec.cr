require "../../../../support/ollama_native"

private alias ON = OllamaNative

describe "pinned Ollama native indexed decoder" do
  it "classifies records, unknown JSON and corrupt JSON before reading fields" do
    decoder = ON.wire.decoder
    decoder.classify(Crig::HttpClient::WireFrame.text(%({"done":42}))).kind.known?.should be_true
    decoder.classify(Crig::HttpClient::WireFrame.text(%({"status":"ok"}))).kind.unknown?.should be_true
    decoder.classify(Crig::HttpClient::WireFrame.text("[1]")).kind.unknown?.should be_true
    decoder.classify(Crig::HttpClient::WireFrame.text("{not json")).kind.corrupt?.should be_true
    expect_raises(Crig::ProviderError) { ON.decode([JSON.parse(%({"done":42,"message":7}))], true) }
  end

  it "splits inline thinking identically whole and one character per record" do
    cases = [
      {" <think>é🙂 文 </think>✅", [{"reasoning", "é🙂 文"}, {"text", "✅"}]},
      {"<think>private</think>\n\nThe answer.", [{"reasoning", "private"}, {"text", "The answer."}]},
      {"\n <think>\nprivate\n</think>\nThe answer.", [{"reasoning", "private"}, {"text", "The answer."}]},
      {"<think>never closed", [{"reasoning", "never closed"}]},
      {"Just an answer.", [{"text", "Just an answer."}]},
      {"private\n</think>\n\nThe answer.", [{"text", "private\n</think>\n\nThe answer."}]},
      {"Use <think>x</think> tags.", [{"text", "Use <think>x</think> tags."}]},
      {"<think>\n\n</think>\n\nThe answer.", [{"text", "The answer."}]},
      {"<think>a </th b</think>c", [{"reasoning", "a </th b"}, {"text", "c"}]},
      {"<thin ice", [{"text", "<thin ice"}]},
    ]
    cases.each do |(content, expected)|
      [ON::MODEL, "qwen3:4b"].each do |model|
        message = JSON.parse({"role" => "assistant", "content" => content}.to_json)
        ON.blocks(ON.decode([ON.whole(message, model: model)], model: model)).should eq(expected)
        records = content.chars.map { |char| ON.record(JSON.parse({"content" => char.to_s}.to_json), model) } + [ON.done(model: model)]
        ON.blocks(ON.decode(records, true, model)).should eq(expected)
      end
    end
  end
end

describe "Ollama native streaming originals" do
  it "joins NDJSON text with complete usage, cached input, model and raw document" do
    records = [ON.record(JSON.parse(%({"role":"assistant","content":"The sky "}))), ON.record(JSON.parse(%({"role":"assistant","content":"is blue."}))), ON.done]
    response = ON.decode(records, true)
    ON.blocks(response).should eq([{"text", "The sky is blue."}])
    response.finish_reason.try(&.kind.stop?).should be_true
    response.usage.input_tokens.should eq(12)
    response.usage.output_tokens.should eq(7)
    response.usage.total_tokens.should eq(19)
    response.usage.cached_input_tokens.should eq(4)
    response.model.should eq(ON::MODEL)
    response.raw.should eq(ON.whole(JSON.parse(%({"role":"assistant","content":"The sky is blue."}))))
  end

  it "keeps native thinking before text and disables inline splitting in both modes" do
    content = "<think>shown</think> as written"
    whole = ON.whole(JSON.parse({"content" => content, "thinking" => "native"}.to_json))
    records = [ON.record(JSON.parse(%({"thinking":"native"}))), ON.record(JSON.parse(%({"content":"<think>shown"}))), ON.record(JSON.parse(%({"content":"</think> as written"}))), ON.done]
    [ON.decode([whole]), ON.decode(records, true)].each do |response|
      ON.blocks(response).should eq([{"reasoning", "native"}, {"text", content}])
    end
    ON.streamed(ON.events_after(records)[1])[0].should eq("<think>shown")
    records = [ON.record(JSON.parse(%({"thinking":"Rayleigh "}))), ON.record(JSON.parse(%({"thinking":"scattering."}))), ON.record(JSON.parse(%({"content":"Blue."}))), ON.done]
    ON.blocks(ON.decode(records, true)).should eq([{"reasoning", "Rayleigh scattering."}, {"text", "Blue."}])
  end

  it "streams ordinary text immediately for any model name" do
    records = ["def", " add", "(a, b):"].map { |text| ON.record(JSON.parse({"content" => text}.to_json), "qwen3-coder:30b") }
    events = ON.events_after(records)
    ON.streamed(events[0]).should eq({"def", ""})
    ON.streamed(events[1])[0].should eq("def add")
    ON.streamed(events[2])[0].should eq("def add(a, b):")
  end

  it "streams reasoning before close and trims only the split boundary whitespace" do
    records = ["<thi", "nk>step one", ", step two", "</think>", "\n\n", "Done."].map { |text| ON.record(JSON.parse({"content" => text}.to_json)) }
    events = ON.events_after(records)
    ON.streamed(events[0]).should eq({"", ""})
    ON.streamed(events[1]).should eq({"", "step one"})
    ON.streamed(events[2]).should eq({"", "step one, step two"})
    ON.streamed(events[4])[0].should eq("")
    ON.streamed(events[5])[0].should eq("Done.")
  end

  it "finds a close tag across records without emitting the partial tag" do
    records = ["<think>plan</th", "ink>Answer"].map { |text| ON.record(JSON.parse({"content" => text}.to_json)) }
    events = ON.events_after(records)
    ON.streamed(events[0]).should eq({"", "plan"})
    ON.streamed(events[1]).should eq({"Answer", "plan"})
    ON.blocks(ON.decode(records + [ON.done], true)).should eq([{"reasoning", "plan"}, {"text", "Answer"}])
  end

  it "keeps unterminated thinking as reasoning and closes text before calls" do
    records = ["<think>", "the answer"].map { |text| ON.record(JSON.parse({"content" => text}.to_json)) }
    ON.streamed(ON.events_after(records)[1]).should eq({"", "the answer"})
    ON.blocks(ON.decode(records + [ON.done("length")], true)).should eq([{"reasoning", "the answer"}])
    records = [ON.record(JSON.parse(%({"content":"Calling."}))), ON.record(JSON.parse(%({"tool_calls":[{"id":"call_1","function":{"name":"lookup","arguments":{}}}]}))), ON.done]
    ON.streamed(ON.events_after(records)[0])[0].should eq("Calling.")
    response = ON.decode(records, true)
    response.choice.map(&.kind.to_s).should eq(%w[Text ToolCall])
    response.tool_calls.size.should eq(1)
  end

  it "writes whole calls with their IDs, native items and original argument fragments" do
    calls = [{"call_a", "Paris"}, {"call_b", "Rome"}].map do |(id, city)|
      JSON.parse({"id" => id, "function" => {"index" => 0, "name" => "weather", "arguments" => {"city" => city}}}.to_json)
    end
    records = calls.map { |call| ON.record(JSON::Any.new({"tool_calls" => JSON::Any.new([call])})) } + [ON.done]
    response = ON.decode(records, true)
    response.tool_calls.map(&.id.wire).should eq(%w[call_a call_b])
    response.tool_calls[0].function.name.should eq("weather")
    response.tool_calls[1].function.arguments["city"].as_s.should eq("Rome")
    response.finish_reason.try(&.kind.tool_calls?).should be_true
    response.choice.map(&.native_item).should eq(calls)
    events = ON.events_after(records).first
    events.any? { |event| event.event.start? && event.tool_name == "weather" }.should be_true
    events.select(&.event.arguments?).map(&.json).should eq([%({"city":"Paris"})])
  end

  it "accepts text or absent arguments and drops nameless or non-object calls" do
    message = JSON.parse(%({"tool_calls":[{"function":{"name":"a","arguments":"{\\"x\\":1}"}},{"function":{"name":"b"}},{"function":{"arguments":{}}},"call"]}))
    response = ON.decode([ON.whole(message)])
    response.tool_calls.size.should eq(2)
    response.tool_calls[0].function.arguments.should eq(JSON.parse(%({"x":1})))
    response.tool_calls[1].function.arguments.as_h.should be_empty
    response.tool_calls.all?(&.id.local?).should be_true
  end

  it "maps stop and length and preserves unknown reasons as failed turns" do
    ["stop", "length", "unload"].each do |reason|
      response = ON.decode([ON.whole(reason: reason)])
      response.finish_reason.try(&.kind.to_s).should eq(reason == "stop" ? "Stop" : reason == "length" ? "Length" : "Other")
      response.stop.failure?.should eq(reason == "unload")
      response.finish_reason.try(&.other).should eq(reason == "unload" ? reason : nil)
    end
  end

  it "reads optional facts leniently and refuses in-band errors or truncated streams" do
    record = JSON.parse(%({"model":7,"message":{"role":"user","content":"kept"},"done":true,"prompt_eval_count":"12","eval_count":7.0,"prompt_eval_cached_count":"4","done_reason":"stop"}))
    response = ON.decode([record])
    ON.blocks(response).should eq([{"text", "kept"}])
    response.usage.total_tokens.should eq(19)
    response.usage.cached_input_tokens.should eq(4)
    [JSON::Any.new("model runner has unexpectedly stopped"), JSON.parse(%({"message":"bad"})), JSON::Any.new(false)].each do |error|
      expect_raises(Crig::ProviderError) { ON.decode([ON.record(JSON.parse(%({"content":"par"}))), JSON::Any.new({"error" => error})], true) }
    end
    expect_raises(Crig::ProviderError) { ON.decode([ON.record(JSON.parse(%({"content":"par"})))], true) }
  end
end

# Pinned `providers/ollama/streaming.rs::{decode,project}` read `u64` counters.
# A counter past the signed range is a number `JSON::Any` cannot hold, so the
# record is fed as its raw bytes; the normalized usage keeps it and its total
# stops at the unsigned maximum.
describe "Ollama full-width usage" do
  it "keeps a full-width count exact and saturates the derived total" do
    maximal = UInt64::MAX
    raw = Crig::JSONUtils.parse_full_width(
      %({"done":true,"prompt_eval_count":#{maximal - 1},"eval_count":3,"prompt_eval_cached_count":#{maximal - 2}})
    )
    usage = Crig::Providers::Ollama::Wire::ChatRecord.usage(raw)
    usage.input_tokens.should eq(maximal - 1)
    usage.output_tokens.should eq(3)
    usage.total_tokens.should eq(maximal)
    usage.cached_input_tokens.should eq(maximal - 2)
  end

  it "reads a full-width record through the wire in both modes" do
    maximal = UInt64::MAX
    body = %({"model":"#{ON::MODEL}","message":{"role":"assistant","content":"answer"},"done":true,"done_reason":"stop","prompt_eval_count":#{maximal - 1},"eval_count":3})
    [false, true].each do |streamed|
      transport = WireSpecStreamTransport.new([Crig::HttpClient::WireFrame.text(body)])
      driver = Crig::Driver::Model.new(ON.wire, transport)
      response = streamed ? driver.stream(ON.request).finish : driver.call(ON.request)
      response.usage.input_tokens.should eq(maximal - 1)
      response.usage.output_tokens.should eq(3)
      response.usage.total_tokens.should eq(maximal)
    end
  end
end
