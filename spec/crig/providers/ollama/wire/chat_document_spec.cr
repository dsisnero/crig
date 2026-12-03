require "../../../../support/ollama_native"

# The `/api/chat` reply a stream of records adds up to (upstream
# `providers/ollama/streaming/document.rs`, v0.44 #2680): the body a unary call
# returns, rebuilt from the frames — and, unlike the interim record the decoder
# used to write, the whole record rather than the counts alone.
private alias ChatDocument = Crig::Providers::Ollama::Wire::ChatDocument

private def ollama_frame(json : String) : Crig::HttpClient::WireFrame
  Crig::HttpClient::WireFrame.text(json)
end

private def ollama_document(*records : String) : JSON::Any
  document = ChatDocument.new
  records.each { |record| document.absorb(ollama_frame(record)) }
  document.finish
end

describe Crig::Providers::Ollama::Wire::ChatDocument do
  it "records nothing for a reply no record added to" do
    ChatDocument.new.finish.should eq(JSON.parse("null"))
  end

  it "folds a record stream into the unary body" do
    document = ollama_document(
      %({"model":"qwen3:8b","created_at":"t0","message":{"role":"assistant","content":"Hel"},"done":false}),
      %({"model":"qwen3:8b","created_at":"t1","message":{"role":"assistant","content":"lo"},"done":false}),
      %({"model":"qwen3:8b","created_at":"t2","message":{"role":"assistant","content":""},"done":true,"done_reason":"stop","total_duration":10,"load_duration":1,"prompt_eval_count":3,"prompt_eval_duration":2,"eval_count":4,"eval_duration":5}),
    )
    document.should eq(JSON.parse(%({
      "model":"qwen3:8b","created_at":"t2","done":true,"done_reason":"stop",
      "total_duration":10,"load_duration":1,"prompt_eval_count":3,
      "prompt_eval_duration":2,"eval_count":4,"eval_duration":5,
      "message":{"role":"assistant","content":"Hello"}
    })))
    document["message"]["content"].as_s.should eq("Hello")
  end

  it "appends thinking and collects the lists a record states" do
    document = ollama_document(
      %({"message":{"content":"a","thinking":"hm "},"images":["x"]}),
      %({"message":{"content":"b","thinking":"more","tool_calls":[{"function":{"name":"lookup"}}]},"images":["y"],"logprobs":[{"token":"a"}]}),
    )
    message = document["message"]
    message["content"].as_s.should eq("ab")
    message["thinking"].as_s.should eq("hm more")
    message["tool_calls"].as_a.size.should eq(1)
    document["images"].as_a.size.should eq(2)
    document["logprobs"].as_a.size.should eq(1)
  end

  it "keeps the last non-null value, and lets a null fill only an absent field" do
    document = ollama_document(
      %({"model":"m","done":false,"extra":null}),
      %({"model":"n","done":null,"total_duration":7}),
      %({"model":null,"done":true,"total_duration":null}),
    )
    document["model"].as_s.should eq("n"), "a null never replaces a stated value"
    document["done"].as_bool.should be_true
    document["total_duration"].as_i.should eq(7), "a null only fills an absent field"
    document["extra"].raw.should be_nil, "a field that only ever arrived as null stays null"
  end

  it "keeps a reply's in-band error beside what arrived before it" do
    document = ollama_document(
      %({"model":"m","message":{"content":"partial"}}),
      %({"error":"model not found"}),
    )
    document["error"].as_s.should eq("model not found")
    document["message"]["content"].as_s.should eq("partial")
  end

  it "ignores a frame that is not a JSON object" do
    document = ChatDocument.new
    document.absorb(ollama_frame("not json"))
    document.absorb(ollama_frame("[1,2]"))
    document.finish.should eq(JSON.parse("null"))
  end

  # The wire names it, and a streamed reply records it as the reply's `raw` —
  # the document the decoder no longer writes.
  it "is the document a streamed wire records" do
    frames = [
      ollama_frame(%({"model":"qwen3:8b","created_at":"t0","message":{"role":"assistant","content":"hi"},"done":false})),
      ollama_frame(%({"model":"qwen3:8b","created_at":"t1","message":{"role":"assistant","content":""},"done":true,"done_reason":"stop","eval_count":2})),
    ]
    wire = Crig::Providers::Ollama::OllamaConfig.new.native_completion("qwen3:8b")
    model = Crig::Driver::Model.new(wire, WireSpecLocalTransport.new(frames))
    request = Crig::Completion::Request::CompletionRequest.new(
      [Crig::Completion::Message.user("hi")],
    )

    response = model.call(request)

    response.raw["message"]["content"].as_s.should eq("hi")
    response.raw["done_reason"].as_s.should eq("stop")
    response.raw["eval_count"].as_i.should eq(2)
    response.provider.should eq("ollama")
  end
end

describe "Ollama original native document restatement" do
  it "a_failed_or_cut_stream_rebuilds_what_arrived" do
    started = %({"model":"llama3.2","created_at":"2026-10-05T00:00:00Z","message":{"role":"assistant","content":"par"},"done":false})
    error = %({"error":"model runner has unexpectedly stopped"})
    expected = JSON.parse(started)
    expected.as_h["error"] = JSON::Any.new("model runner has unexpectedly stopped")
    ollama_document(started, error).should eq(expected)
    ollama_document(started).should eq(JSON.parse(started))
    Crig::Providers::Ollama::Wire::ChatDocument.new.finish.should eq(JSON::Any.new(nil))
  end
end

describe "Ollama original full native restatement" do
  it "a_stream_rebuilds_the_unary_body" do
    model = "llama3.2"
    records = [
      JSON.parse(%({"model":"llama3.2","created_at":"2026-10-05T00:00:00Z","message":{"role":"assistant","content":"","thinking":"Add "},"done":false,"logprobs":[{"token":"Add","logprob":-0.25}]})),
      JSON.parse(%({"model":"llama3.2","created_at":"2026-10-05T00:00:00Z","message":{"role":"assistant","content":"","thinking":"them."},"done":false,"logprobs":[{"token":"them","logprob":-0.25}]})),
      JSON.parse(%({"model":"llama3.2","created_at":"2026-10-05T00:00:00Z","message":{"role":"assistant","content":"","tool_calls":[{"id":"call_1","function":{"name":"add","arguments":{"a":2,"b":3}}}]},"done":false})),
      JSON.parse(%({"model":"llama3.2","created_at":"2026-10-05T00:00:00Z","message":{"role":"assistant","content":"Adding","tool_calls":[{"id":"call_2","function":{"name":"add","arguments":{"a":2,"b":3}}}]},"done":false})),
      OllamaNative.record(JSON.parse(%({"role":"assistant","content":" now."})), model), OllamaNative.done,
    ]
    expected = OllamaNative.whole(JSON.parse(%({"role":"assistant","content":"Adding now.","thinking":"Add them.","tool_calls":[{"id":"call_1","function":{"name":"add","arguments":{"a":2,"b":3}}},{"id":"call_2","function":{"name":"add","arguments":{"a":2,"b":3}}}]})))
    expected.as_h["logprobs"] = JSON.parse(%([{"token":"Add","logprob":-0.25},{"token":"them","logprob":-0.25}]))
    document = ChatDocument.new
    records.each { |record| document.absorb(ollama_frame(record.to_json)) }
    document.finish.should eq(expected)
    OllamaNative.decode(records, true).raw.should eq(expected)
  end
end
