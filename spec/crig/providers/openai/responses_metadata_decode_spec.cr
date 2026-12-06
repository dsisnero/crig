require "../../../spec_helper"
require "../../../support/responses_wire_fold"

# Ported from `providers/openai/responses_api/tests.rs` (upstream #2483,
# #2493, #2531) and `responses_api/streaming/tests.rs`. An echoed metadata
# field whose value disagrees with its Rust type must never discard the
# response: each key is decoded on its own, a mistyped key is dropped, and
# a sibling key still decodes.
private def openai_responses_metadata_body(top_p : String = %({"value":0.95})) : String
  <<-JSON
  {
    "id":"resp_123","object":"response","created_at":0,"status":"completed",
    "model":"MiniMax-M2","top_p":#{top_p},"service_tier":"default",
    "output":[{
      "type":"function_call","id":"fc_1","call_id":"call_1",
      "name":"get_weather","arguments":"{\\"location\\":\\"Paris\\"}",
      "status":"completed"
    }],
    "usage":{"input_tokens":10,"output_tokens":5,"total_tokens":15}
  }
  JSON
end

private def openai_responses_metadata_decode(body : String) : Crig::Completion::CompletionResponse(JSON::Any)
  wire = Crig::Providers::OpenAI::OpenAIConfig
    .with_key(Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "key")
    .responses("gpt-5.4")
  request = Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("hi")],
  )
  prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
  Crig::Providers::OpenAI.decode_terminal_response(wire, prepared, JSON.parse(body))
end

describe "OpenAI Responses lenient metadata decode (upstream #2483, #2493, #2531)" do
  it "tolerates an object-shaped top_p without discarding the response" do
    response = openai_responses_metadata_decode(openai_responses_metadata_body)

    # The mistyped field is the provider's own value in the document; the
    # reply's content and usage still fold.
    response.raw["top_p"]["value"].as_f.should eq(0.95)
    function_call = response.choice.compact_map(&.tool_call).first
    function_call.function.name.should eq("get_weather")
    response.usage.total_tokens.should eq(15)
  end

  it "reads a numeric top_p off the reply document" do
    response = openai_responses_metadata_decode(openai_responses_metadata_body(%(0.95)))

    response.raw["top_p"].as_f.should eq(0.95)
    response.choice.compact_map(&.tool_call).size.should eq(1)
  end

  it "keeps a mistyped field beside the ones that decode" do
    body = %({
      "id":"resp_123","object":"response","created_at":0,"status":"completed",
      "model":"MiniMax-M2","store":"not-a-bool","top_p":0.5,
      "prompt_cache_key":"cache-1","output":[]
    })
    response = openai_responses_metadata_decode(body)

    response.raw["store"].as_s.should eq("not-a-bool")
    response.raw["top_p"].as_f.should eq(0.5)
    response.raw["prompt_cache_key"].as_s.should eq("cache-1")
    response.choice.should be_empty
  end

  it "keeps the reply's own metadata verbatim" do
    body = %({
      "id":"resp_123","object":"response","created_at":0,"status":"completed",
      "model":"MiniMax-M2","top_p":1.0,"store":true,"metadata":{"k":"v"},
      "service_tier":"default","output":[],"usage":{"input_tokens":10,"output_tokens":5,"total_tokens":15}
    })
    response = openai_responses_metadata_decode(body)

    response.raw.should eq(JSON.parse(body))
    response.usage.total_tokens.should eq(15)
  end
end

describe "OpenAI Responses streamed terminal lenient metadata (upstream #2483)" do
  it "keeps the terminal usage when top_p is object-shaped" do
    model = Crig::Providers::OpenAI::ResponsesCompletionModel.new(
      Crig::Providers::OpenAI::Client.new("test-key"), "MiniMax-M2"
    )
    response = {
      "id"         => "resp_123",
      "object"     => "response",
      "created_at" => 0,
      "status"     => "completed",
      "model"      => "MiniMax-M2",
      "top_p"      => {"value" => 0.95},
      "usage"      => {"input_tokens" => 10, "output_tokens" => 5, "total_tokens" => 15},
      "output"     => [] of JSON::Any,
    }
    event = JSON.parse({"type" => "response.completed", "sequence_number" => 1, "response" => response}.to_json)

    _choices, final = responses_wire_items([event], "MiniMax-M2")

    final.should_not be_nil
    final.not_nil!.usage.total_tokens.should eq(15)
    final.not_nil!.usage.input_tokens.should eq(10)
  end
end
