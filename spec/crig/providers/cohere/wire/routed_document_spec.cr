require "../../../../spec_helper"

# The reassembler of a Cohere reply on either API (upstream
# `providers/cohere/wire/document.rs`): each frame goes to the reassembler of
# the API whose shape it has, as the decoder routes it, and the reply's document
# is the native API's once a native frame arrived.
private alias CohereRouted = Crig::Providers::Cohere::Wire::RoutedDocument

private def cohere_routed_document : CohereRouted
  Crig::Providers::Cohere::Wire::Chat.new(
    Crig::Providers::Cohere::CohereConfig.new("test-key"),
    "command-a-03-2025",
  ).reassembler.as(CohereRouted)
end

private def cohere_routed(frames : Array(String)) : JSON::Any
  document = cohere_routed_document
  frames.each { |frame| document.absorb(Crig::HttpClient::WireFrame.text(frame)) }
  document.finish
end

# A native Cohere reply streamed: the message start, one text part, its end.
private def cohere_native_frames : Array(String)
  [
    %({"id":"resp_1","type":"message-start","delta":{"message":{"role":"assistant","content":[]}}}),
    %({"type":"content-start","index":0,"delta":{"message":{"content":{"type":"text","text":""}}}}),
    %({"type":"content-delta","index":0,"delta":{"message":{"content":{"text":"hi"}}}}),
    %({"type":"message-end","delta":{"finish_reason":"COMPLETE","usage":{"tokens":{"input_tokens":1,"output_tokens":1}}}}),
  ]
end

# An OpenAI-shaped (Compatibility API) reply streamed: two text chunks and the
# usage chunk.
private def cohere_compatibility_frames : Array(String)
  [
    %({"id":"chatcmpl-1","object":"chat.completion.chunk","model":"m","choices":[{"index":0,"delta":{"content":"po"}}]}),
    %({"id":"chatcmpl-1","object":"chat.completion.chunk","model":"m","choices":[{"index":0,"delta":{"content":"ng"},"finish_reason":"stop"}]}),
    %({"id":"chatcmpl-1","object":"chat.completion.chunk","model":"m","choices":[],"usage":{"prompt_tokens":1,"completion_tokens":1,"total_tokens":2}}),
  ]
end

describe Crig::Providers::Cohere::Wire::RoutedDocument do
  it "rebuilds the native chat response a native stream states" do
    cohere_routed(cohere_native_frames).should eq(JSON.parse(<<-JSON))
      {"id":"resp_1","finish_reason":"COMPLETE",
       "usage":{"tokens":{"input_tokens":1,"output_tokens":1}},
       "message":{"role":"assistant","content":[{"type":"text","text":"hi"}]}}
      JSON
  end

  # Frames of the Compatibility API rebuild the `chat.completion` body that API's
  # unary reply is.
  it "rebuilds the OpenAI body a compatibility stream states" do
    cohere_routed(cohere_compatibility_frames).should eq(JSON.parse(<<-JSON))
      {"id":"chatcmpl-1","object":"chat.completion","model":"m",
       "choices":[{"index":0,"message":{"content":"pong"},"finish_reason":"stop"}],
       "usage":{"prompt_tokens":1,"completion_tokens":1,"total_tokens":2}}
      JSON
  end

  # Once a native frame arrived the reply is the native API's, whatever the
  # compatibility reassembler holds.
  it "answers with the native document once a native frame arrived" do
    document = cohere_routed(cohere_compatibility_frames + cohere_native_frames)

    document["id"].as_s.should eq("resp_1")
    document["message"]["content"][0]["text"].as_s.should eq("hi")
    document["choices"]?.should be_nil
  end

  # Cohere's error body is `{"id":…, "message":"…"}`: it is the decoder's
  # failure, and neither reassembler takes it.
  it "leaves an error body out of both documents" do
    cohere_routed([%({"id":"err_1","message":"invalid request"})]).should eq(JSON.parse("null"))
    cohere_routed([%("[DONE]")]).should eq(JSON.parse("null"))
    cohere_routed([] of String).should eq(JSON.parse("null"))
  end
end
