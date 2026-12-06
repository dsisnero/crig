require "../../../spec_helper"

# A Responses reply's top-level `reasoning` value is metadata the reply document
# keeps. It never becomes assistant content: the native decoder builds reasoning
# blocks from the `output` items alone, and the raw document states the value as
# the provider sent it.
private def openai_reasoning_metadata_reply(reasoning : String) : String
  %({"id":"resp_1","object":"response","status":"completed","model":"gpt-5.4","reasoning":#{reasoning},"output":[{"type":"message","id":"msg_1","status":"completed","role":"assistant","content":[{"type":"output_text","annotations":[],"text":"done"}]}]})
end

private def openai_reasoning_metadata_decode(reasoning : String) : Crig::Completion::CompletionResponse(JSON::Any)
  body = openai_reasoning_metadata_reply(reasoning)
  wire = Crig::Providers::OpenAI::OpenAIConfig.with_key(
    Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "key").responses("gpt-5.4")
  driver = Crig::Driver::Model.new(
    wire,
    WireSpecLocalTransport.new([Crig::HttpClient::WireFrame.text(body)], document: JSON.parse(body)),
  )
  driver.call(Crig::Completion::Request::CompletionRequest.new(chat_history: [Crig::Completion::Message.user("q")]))
end

describe "Responses API reasoning metadata" do
  it "keeps an object-shaped value in the raw document without making it content" do
    response = openai_reasoning_metadata_decode(%({"effort":"low","summary":[{"type":"summary_text","text":"step 1"}]}))

    response.choice.count(&.kind.reasoning?).should eq(0)
    response.raw_response["reasoning"]["effort"].as_s.should eq("low")
  end

  it "reads a string-shaped value as the reply's reasoning when it states no item" do
    response = openai_reasoning_metadata_decode(%("step by step reasoning"))

    # The decoder folds a top-level string into one reasoning block (the
    # provider stated its reasoning as text), and the document keeps it.
    response.choice.compact_map(&.reasoning).map(&.text).should eq(["step by step reasoning"])
    response.raw_response["reasoning"].as_s.should eq("step by step reasoning")
  end

  it "does not duplicate a top-level string beside a structured reasoning item" do
    body = %({"id":"resp_1","object":"response","status":"completed","model":"gpt-5.4","reasoning":"provider top-level text","output":[{"type":"reasoning","id":"rs_123","summary":[{"type":"summary_text","text":"structured summary"}]},{"type":"message","id":"msg_1","status":"completed","role":"assistant","content":[{"type":"output_text","annotations":[],"text":"done"}]}]})
    wire = Crig::Providers::OpenAI::OpenAIConfig.with_key(
      Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "key").responses("gpt-5.4")
    driver = Crig::Driver::Model.new(
      wire,
      WireSpecLocalTransport.new([Crig::HttpClient::WireFrame.text(body)], document: JSON.parse(body)),
    )
    response = driver.call(Crig::Completion::Request::CompletionRequest.new(chat_history: [Crig::Completion::Message.user("q")]))

    response.choice.count(&.kind.reasoning?).should eq(1)
    response.choice.compact_map(&.reasoning).map(&.text).should eq(["structured summary"])
    response.raw_response["reasoning"].as_s.should eq("provider top-level text")
  end
end
