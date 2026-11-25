require "../../../../spec_helper"
require "../../../../support/gemini_generate_content"

# The `generateContent` body a stream of chunks adds up to (upstream
# `providers/gemini/streaming/document.rs`): a streamed reply's `raw` is the body
# a unary reply is, so one reading of `raw` serves both.
#
# Built here, not recorded: no committed recording answers one turn both unary
# and streamed on this wire, and several of the joining rules no record
# exercises (upstream's `document/tests.rs` says the same).
private alias GenerateContentDocument = Crig::Providers::Gemini::Wire::GenerateContentDocument

private def gemini_chunk_frame(chunk : JSON::Any) : Crig::HttpClient::WireFrame
  Crig::HttpClient::WireFrame.text(chunk.to_json)
end

# The document `chunks` add up to.
private def gemini_chunks_folded(chunks : Array(JSON::Any)) : JSON::Any
  document = GenerateContentDocument.new
  chunks.each { |chunk| document.absorb(gemini_chunk_frame(chunk)) }
  document.finish
end

# A chunk of the first candidate holding `parts`.
private def gemini_parts_chunk(parts : JSON::Any) : JSON::Any
  JSON.parse(
    %({"candidates":[{"content":{"parts":#{parts.to_json},"role":"model"},"index":0}]}))
end

# The parts of the first candidate of `document`.
private def gemini_first_parts(document : JSON::Any) : JSON::Any
  document["candidates"][0]["content"]["parts"]
end

# The reply `body` is, read as a unary reply: its bytes are its document.
private def gemini_body_reply(body : String, model : String = "gemini-2.5-flash")
  transport = WireSpecLocalTransport.new(
    [Crig::HttpClient::WireFrame.text(body)],
    document: JSON.parse(body),
  )
  Crig::Driver::Model.new(
    Crig::Providers::Gemini::GeminiConfig.new("test-key").completion(model),
    transport,
  ).call(gemini_wire_request)
end

describe Crig::Providers::Gemini::Wire::GenerateContentDocument do
  it "joins a text run into one part, its trailing signature with it" do
    document = gemini_chunks_folded([
      gemini_parts_chunk(JSON.parse(%([{"text":"Hel"}]))),
      gemini_parts_chunk(JSON.parse(%([{"text":"lo"}]))),
      gemini_parts_chunk(JSON.parse(%([{"text":"","thoughtSignature":"sig"}]))),
    ])

    gemini_first_parts(document).should eq(
      JSON.parse(%([{"text":"Hello","thoughtSignature":"sig"}])),
    )
  end

  it "keeps a thought run and an answer run as separate parts" do
    document = gemini_chunks_folded([
      gemini_parts_chunk(JSON.parse(%([{"text":"Let me ","thought":true}]))),
      gemini_parts_chunk(JSON.parse(%([{"text":"think.","thought":true}]))),
      gemini_parts_chunk(JSON.parse(%([{"text":"Red","thoughtSignature":"sig"}]))),
      gemini_parts_chunk(JSON.parse(%([{"text":"."}]))),
    ])

    gemini_first_parts(document).should eq(JSON.parse(<<-JSON))
      [{"text":"Let me think.","thought":true},
       {"text":"Red.","thoughtSignature":"sig"}]
      JSON
  end

  it "starts a part of its own for a second signature" do
    document = gemini_chunks_folded([
      gemini_parts_chunk(JSON.parse(%([{"text":"a","thoughtSignature":"one"}]))),
      gemini_parts_chunk(JSON.parse(%([{"text":"b","thoughtSignature":"two"}]))),
    ])

    gemini_first_parts(document).should eq(JSON.parse(<<-JSON))
      [{"text":"a","thoughtSignature":"one"},
       {"text":"b","thoughtSignature":"two"}]
      JSON
  end

  it "carries nothing for an empty text part with no signature" do
    call = JSON.parse(
      %({"functionCall":{"name":"add","args":{"x":1}},"thoughtSignature":"sig"}))
    last = gemini_parts_chunk(JSON.parse(%([{"text":""}])))
    last.as_h["candidates"].as_a[0].as_h["finishReason"] = JSON::Any.new("STOP")

    document = gemini_chunks_folded([
      gemini_parts_chunk(JSON.parse(%([#{call.to_json}]))),
      last,
    ])

    gemini_first_parts(document).should eq(JSON.parse(%([#{call.to_json}])))
    document["candidates"][0]["finishReason"].as_s.should eq("STOP")
  end

  # A part that holds only a signature joins the part before it, or stays for
  # the next one to take.
  it "joins a bare signature to the part before it or the next one" do
    call = JSON.parse(%({"functionCall":{"name":"add"}}))
    after = gemini_chunks_folded([
      gemini_parts_chunk(JSON.parse(%([#{call.to_json}]))),
      gemini_parts_chunk(JSON.parse(%([{"thoughtSignature":"sig"}]))),
    ])
    before = gemini_chunks_folded([
      gemini_parts_chunk(JSON.parse(%([{"thoughtSignature":"sig"}]))),
      gemini_parts_chunk(JSON.parse(%([#{call.to_json}]))),
    ])

    gemini_first_parts(after).should eq(
      JSON.parse(%([{"functionCall":{"name":"add"},"thoughtSignature":"sig"}])),
    )
    gemini_first_parts(before).should eq(gemini_first_parts(after))
  end

  it "keeps candidates by their index" do
    chunk = ->(index : Int64, text : String) do
      JSON.parse(
        %({"candidates":[{"content":{"parts":[{"text":"#{text}"}]},"index":#{index}}]}))
    end

    document = gemini_chunks_folded([chunk.call(1_i64, "b"), chunk.call(0_i64, "a"), chunk.call(1_i64, "c")])

    document["candidates"].should eq(JSON.parse(<<-JSON))
      [{"content":{"parts":[{"text":"bc"}]},"index":1},
       {"content":{"parts":[{"text":"a"}]},"index":0}]
      JSON
  end

  # Citations append, `promptFeedback` keeps its first value, and every other
  # field keeps its last non-null one (a `null` only fills an absent key).
  it "appends citations and keeps the last non-null value of every other field" do
    chunk = ->(source : String, tokens : Int64) do
      JSON.parse(<<-JSON)
        {"candidates":[{"citationMetadata":{"citationSources":[{"uri":"#{source}"}]},
          "finishMessage":null,"index":0}],
         "usageMetadata":{"totalTokenCount":#{tokens}},"modelVersion":null}
        JSON
    end
    first = chunk.call("https://a.example", 3_i64)
    first.as_h["modelVersion"] = JSON::Any.new("gemini-2.5-flash")
    first.as_h["promptFeedback"] = JSON.parse(%({"safetyRatings":[]}))
    second = chunk.call("https://b.example", 5_i64)
    second.as_h["promptFeedback"] = JSON.parse(%({"blockReason":"OTHER"}))

    gemini_chunks_folded([first, second]).should eq(JSON.parse(<<-JSON))
      {"candidates":[{"citationMetadata":{"citationSources":[
          {"uri":"https://a.example"},
          {"uri":"https://b.example"}]},
        "finishMessage":null,"index":0}],
       "usageMetadata":{"totalTokenCount":5},
       "modelVersion":"gemini-2.5-flash",
       "promptFeedback":{"safetyRatings":[]}}
      JSON
  end

  it "has no document for a reply that stated no chunk" do
    gemini_chunks_folded([] of JSON::Any).should eq(JSON.parse("null"))

    document = GenerateContentDocument.new
    document.absorb(gemini_chunk_frame(JSON.parse(%("not json"))))
    document.finish.should eq(JSON.parse("null"))
  end

  # The streamed reply's `raw` is the body a unary reply's bytes are.
  it "streams the body a unary reply states" do
    body = <<-JSON
      {"candidates":[{"content":{"parts":[{"text":"cedar"}],"role":"model"},
        "finishReason":"STOP","index":0}],
       "modelVersion":"gemini-2.5-flash","responseId":"id_1",
       "usageMetadata":{"candidatesTokenCount":2,"promptTokenCount":22,"totalTokenCount":24}}
      JSON
    # The same turn as the stream states it: the text, then the terminal chunk.
    streamed = gemini_stream([
      %({"candidates":[{"content":{"parts":[{"text":"ce"}],"role":"model"},"index":0}],"modelVersion":"gemini-2.5-flash","responseId":"id_1"}),
      %({"candidates":[{"content":{"parts":[{"text":"dar"}],"role":"model"},"index":0}],"modelVersion":"gemini-2.5-flash","responseId":"id_1"}),
      %({"candidates":[{"content":{"parts":[],"role":"model"},"finishReason":"STOP","index":0}],"usageMetadata":{"candidatesTokenCount":2,"promptTokenCount":22,"totalTokenCount":24},"modelVersion":"gemini-2.5-flash","responseId":"id_1"}),
    ])
    buffered = gemini_body_reply(body)

    streamed.raw_response.should eq(buffered.raw_response)
    streamed.raw_response.should eq(JSON.parse(body))
  end
end
