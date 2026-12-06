require "../../spec_helper"
require "log/spec"

# A passthrough parameter that duplicates a typed field (upstream
# `completion/request.rs`'s `shadowed_typed_fields` and the
# `additional_params_precedence` cells, #2600): the provider's conversion
# decides which spelling wins, so the request names the key it is overriding
# instead of sending both silently.
private def shadowed_fields(
  params : JSON::Any?,
  typed : Array(Tuple(String, Bool)),
) : Array(String)
  Crig::Completion::Request.shadowed_typed_fields(params, typed)
end

private def shadowed_builder : Crig::Completion::Request::CompletionRequestBuilder
  Crig::Completion::Request::CompletionRequestBuilder.from_prompt("p")
    .additional_params(JSON.parse(%({"temperature":0.9,"max_tokens":10})))
end

describe "a request's shadowed typed fields (v0.43)" do
  it "is the intersection with the typed fields the request sets" do
    params = JSON.parse(%({"temperature":0.9,"top_p":0.5,"max_tokens":10}))

    shadowed_fields(
      params,
      [{"temperature", true}, {"max_tokens", false}, {"model", true}],
    ).should eq(["temperature"])

    # A non-object passthrough shadows nothing, and neither does an absent one.
    shadowed_fields(JSON.parse("[1]"), [{"temperature", true}]).should be_empty
    shadowed_fields(nil, [{"temperature", true}]).should be_empty
  end

  it "is named by the setter that sets the field the passthrough already carries" do
    Log.capture do |logs|
      shadowed_builder.temperature(0.2)

      logs.check(:warn, /additional_params overrides the typed `temperature` field/)
    end
  end

  it "is silent when the passthrough carries no such key" do
    Log.capture do |logs|
      Crig::Completion::Request::CompletionRequestBuilder.from_prompt("p")
        .additional_params(JSON.parse(%({"top_p":0.5})))
        .temperature(0.2)
        .max_tokens(64_i64)

      logs.empty
    end
  end

  it "says the provider combines the typed field when the passthrough names tools or a schema" do
    tool = Crig::Completion::ToolDefinition.new(
      "lookup",
      "a tool",
      JSON.parse(%({"type":"object"})),
    )
    builder = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("p")
      .additional_params(JSON.parse(%({"tools":[{"type":"web_search"}]})))

    Log.capture do |logs|
      builder.tools([tool])
      logs.check(:warn, /additional_params also carries `tools`/)

      builder = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("p")
        .additional_params(JSON.parse(%({"response_format":{"type":"json_object"}})))
      builder.output_schema(JSON.parse(%({"type":"object"})))
      logs.check(:warn, /additional_params also carries `response_format`/)
    end
  end

  it "merges a second passthrough into the first, and clears with none" do
    builder = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("p")
      .additional_params(JSON.parse(%({"a":1})))
      .additional_params(JSON.parse(%({"b":2})))

    request = builder.build
    request.additional_params.should eq(JSON.parse(%({"a":1,"b":2})))

    cleared = builder.additional_params_opt(nil).temperature(0.5).temperature_opt(nil).build
    cleared.additional_params.should be_nil
    cleared.temperature.should be_nil
  end

  # The merge is key by key, not a deep merge: a later value replaces an
  # earlier one whole, and a later parameter that is not an object keeps what
  # the earlier calls set (upstream `json_utils::merge_params`).
  it "replaces a shared key whole and keeps an earlier object beside a non-object" do
    nested = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("p")
      .additional_params(JSON.parse(%({"a":{"x":1}})))
      .additional_params(JSON.parse(%({"a":{"y":2}})))
      .build
    nested.additional_params.should eq(JSON.parse(%({"a":{"y":2}})))

    kept = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("p")
      .additional_params(JSON.parse(%({"a":1})))
      .additional_params(JSON.parse(%("text")))
      .build
    kept.additional_params.should eq(JSON.parse(%({"a":1})))
  end

  it "warns once for a batch of tools, when the batch first adds them" do
    Log.capture do |logs|
      builder = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("p")
        .additional_params(JSON.parse(%({"tools":[{"type":"web_search"}]})))
      tool = Crig::Completion::ToolDefinition.new(
        "lookup",
        "a tool",
        JSON.parse(%({"type":"object"})),
      )

      # The port's builder is immutable: the second step starts from the first.
      updated = builder.tool(tool)
      updated.tools([tool, tool])

      logs.check(:warn, /additional_params also carries `tools`/)
      logs.empty
    end
  end
end
