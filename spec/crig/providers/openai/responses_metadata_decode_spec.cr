require "../../../spec_helper"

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

private def openai_responses_metadata_parameters(body : String) : Crig::Providers::OpenAI::AdditionalParameters
  payload = Crig::Providers::OpenAI::CompletionResponsePayload.from_json(body)
  Crig::Providers::OpenAI::AdditionalParameters.from_json_value(payload.additional_parameters)
end

describe "OpenAI Responses lenient metadata decode (upstream #2483, #2493, #2531)" do
  it "tolerates an object-shaped top_p without discarding the response" do
    payload = Crig::Providers::OpenAI::CompletionResponsePayload.from_json(
      openai_responses_metadata_body
    )
    parameters = Crig::Providers::OpenAI::AdditionalParameters.from_json_value(
      payload.additional_parameters
    )

    parameters.top_p.should be_nil
    parameters.service_tier.not_nil!.to_wire.should eq("default")
    function_call = payload.output.first.function_call
    function_call.should_not be_nil
    function_call.not_nil!.name.should eq("get_weather")
    payload.usage.not_nil!.total_tokens.should eq(15)
  end

  it "decodes a numeric top_p" do
    payload = Crig::Providers::OpenAI::CompletionResponsePayload.from_json(
      openai_responses_metadata_body(%(0.95))
    )
    parameters = Crig::Providers::OpenAI::AdditionalParameters.from_json_value(
      payload.additional_parameters
    )

    parameters.top_p.should eq(0.95)
    payload.output.first.function_call.should_not be_nil
  end

  it "drops only the mistyped metadata key" do
    body = %({
      "id":"resp_123","object":"response","created_at":0,"status":"completed",
      "model":"MiniMax-M2","store":"not-a-bool","top_p":0.5,
      "prompt_cache_key":"cache-1","output":[]
    })
    parameters = openai_responses_metadata_parameters(body)

    parameters.store.should be_nil
    parameters.top_p.should eq(0.5)
    parameters.prompt_cache_key.should eq("cache-1")
  end

  it "round-trips the echoed metadata it decoded" do
    body = %({
      "id":"resp_123","object":"response","created_at":0,"status":"completed",
      "model":"MiniMax-M2","top_p":1.0,"store":true,"metadata":{"k":"v"},
      "service_tier":"default","output":[],"usage":{"input_tokens":10,"output_tokens":5,"total_tokens":15}
    })
    payload = Crig::Providers::OpenAI::CompletionResponsePayload.from_json(body)
    serialized = payload.to_json_value

    serialized["top_p"].should eq(JSON.parse("1.0"))
    serialized["store"].should eq(JSON.parse("true"))
    serialized["metadata"].should eq(JSON.parse(%({"k":"v"})))
    serialized["service_tier"].should eq(JSON.parse(%("default")))
    serialized["model"].should eq(JSON.parse(%("MiniMax-M2")))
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
    event = {"type" => "response.completed", "sequence_number" => 1, "response" => response}
    body = "data: #{event.to_json}\n\n"

    raw_choices = model.parse_streaming_choices(body)
    terminal = raw_choices.compact_map(&.final_response).last

    terminal.should_not be_nil
    terminal.not_nil!.usage.total_tokens.should eq(15)
    terminal.not_nil!.usage.input_tokens.should eq(10)
  end
end
