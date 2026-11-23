require "../../spec_helper"

# The request builder's plain-value contract (ported from
# `completion/request/plain_value_tests.rs`, upstream #2600): every setter folds
# into the request in call order, `nil` clears, and a provider-hosted tool is
# appended to `additional_params.tools` — where a later `additional_params`
# replaces or clears it. Upstream compares whole requests through their JSON;
# the port's request carries its documents and provider tools as fields, so the
# cells compare those fields and the passthrough payload together.
private alias PlainBuilder = Crig::Completion::Request::CompletionRequestBuilder
private alias PlainRequest = Crig::Completion::Request::CompletionRequest
private alias PlainProviderTool = Crig::Completion::Request::ProviderToolDefinition

private def plain_tool(name : String) : Crig::Completion::ToolDefinition
  Crig::Completion::ToolDefinition.new(
    name,
    "the #{name} tool",
    JSON.parse(%({"type":"object"})),
  )
end

private def plain_document(id : String) : Crig::Completion::Request::Document
  Crig::Completion::Request::Document.new(id, "text of #{id}")
end

# Every message's text blocks, flattened in order: the conversation as the
# request carries it, whichever role each turn has.
private def plain_parts(request : PlainRequest) : Array(String)
  request.chat_history.flat_map do |message|
    message.content.compact_map do |part|
      case part
      when Crig::Completion::UserContent      then part.text.try(&.text)
      when Crig::Completion::AssistantContent then part.text.try(&.text)
      end
    end
  end
end

describe "the request builder's plain values (v0.43)" do
  it "starts as the one user message" do
    built = PlainBuilder.new("hi").build

    built.chat_history.size.should eq(1)
    built.chat_history.first.role.user?.should be_true
    plain_parts(built).should eq(["hi"])
    built.preamble.should be_nil
  end

  it "puts the preamble first and the prompt last" do
    # Upstream inserts a `Message::System` at the head of the history rather
    # than keeping a field, so one preamble is the leading system turn.
    built = PlainBuilder.new("prompt")
      .message(Crig::Completion::Message.user("earlier"))
      .preamble("system")
      .build

    built.chat_history.map { |message| message.role.to_s }.should eq(["System", "User", "User"])
    plain_parts(built).should eq(["system", "earlier", "prompt"])
    built.preamble.should be_nil
    built.system_instructions.should eq("system")
  end

  it "adds a second preamble ahead of the first" do
    built = PlainBuilder.new("prompt")
      .message(Crig::Completion::Message.user("earlier"))
      .preamble("first")
      .preamble("second")
      .build

    plain_parts(built).should eq(["second", "first", "earlier", "prompt"])
  end

  it "puts a message and messages before the prompt, in order" do
    built = PlainBuilder.new("prompt")
      .message(Crig::Completion::Message.user("one"))
      .messages([
        Crig::Completion::Message.assistant("two"),
        Crig::Completion::Message.user("three"),
      ])
      .build

    plain_parts(built).should eq(["one", "two", "three", "prompt"])
  end

  it "appends documents in order" do
    built = PlainBuilder.new("p")
      .document(plain_document("a"))
      .documents([plain_document("b"), plain_document("c")])
      .build

    built.documents.map(&.id).should eq(%w[a b c])
  end

  it "appends tools in order" do
    built = PlainBuilder.new("p")
      .tool(plain_tool("a"))
      .tools([plain_tool("b"), plain_tool("c")])
      .build

    built.tools.map(&.name).should eq(%w[a b c])
  end

  it "lands provider tools in additional_params' tools" do
    built = PlainBuilder.new("p")
      .additional_params(JSON.parse(%({"top_p":0.5})))
      .provider_tool(PlainProviderTool.new("web_search"))
      .provider_tools([
        PlainProviderTool.new("code").with_config("x", JSON.parse("1")),
      ])
      .build

    params = built.additional_params.not_nil!
    params["top_p"].as_f.should eq(0.5)
    params["tools"].as_a.map(&.to_json).should eq(
      [
        JSON.parse(%({"type":"web_search"})),
        JSON.parse(%({"type":"code","x":1})),
      ].map(&.to_json)
    )
  end

  it "lets a later additional_params replace the provider tools, and nil clear them" do
    replaced = PlainBuilder.new("p")
      .provider_tool(PlainProviderTool.new("web_search"))
      .additional_params(JSON.parse(%({"tools":[{"type":"x"}]})))
      .build
    replaced.additional_params.not_nil!["tools"].as_a.map(&.to_json).should eq(
      [JSON.parse(%({"type":"x"}))].map(&.to_json)
    )

    cleared = PlainBuilder.new("p")
      .provider_tool(PlainProviderTool.new("web_search"))
      .additional_params_opt(nil)
      .build
    cleared.additional_params.should be_nil

    # Set first, the parameters keep their tools and the provider tools follow.
    kept = PlainBuilder.new("p")
      .additional_params(JSON.parse(%({"tools":[{"type":"x"}]})))
      .provider_tool(PlainProviderTool.new("web_search"))
      .build
    kept.additional_params.not_nil!["tools"].as_a.map(&.to_json).should eq(
      [JSON.parse(%({"type":"x"})), JSON.parse(%({"type":"web_search"}))].map(&.to_json)
    )
  end

  it "sets the sampling fields, and none clears them" do
    built = PlainBuilder.new("p")
      .temperature(0.2)
      .max_tokens(64_i64)
      .tool_choice(Crig::Completion::ToolChoice.required)
      .model("gpt-5.2")
      .record_content_telemetry(true)
      .build

    built.temperature.should eq(0.2)
    built.max_tokens.should eq(64_i64)
    built.tool_choice.not_nil!.kind.required?.should be_true
    built.model.should eq("gpt-5.2")
    built.record_telemetry_content.should be_true

    cleared = PlainBuilder.new("p")
      .temperature(0.2)
      .max_tokens(64_i64)
      .tool_choice(Crig::Completion::ToolChoice.required)
      .model("gpt-5.2")
      .record_content_telemetry(true)
      .temperature_opt(nil)
      .max_tokens_opt(nil)
      .model_opt(nil)
      .record_content_telemetry(false)
      .build

    cleared.temperature.should be_nil
    cleared.max_tokens.should be_nil
    cleared.model.should be_nil
    cleared.record_telemetry_content.should be_false
    # Only what was never cleared survives.
    cleared.tool_choice.not_nil!.kind.required?.should be_true
  end

  it "sets the output schema, and none clears it" do
    schema = JSON.parse(%({"type":"object","title":"Answer"}))
    built = PlainBuilder.new("p").output_schema(schema).build
    built.output_schema.should eq(schema)

    PlainBuilder.new("p").output_schema(schema).output_schema_opt(nil).build
      .output_schema.should be_nil
  end

  it "converts every prompt form to the same request" do
    from_string = PlainBuilder.new("hi").build
    from_message = PlainBuilder.new(Crig::Completion::Message.user("hi")).build

    plain_parts(from_string).should eq(plain_parts(from_message))
    from_string.documents.should be_empty
    from_string.tools.should be_empty
  end

  it "sends a conversation as given, and rejects an empty one" do
    history = [
      Crig::Completion::Message.system("s"),
      Crig::Completion::Message.user("q"),
      Crig::Completion::Message.assistant("a"),
      Crig::Completion::Message.user("q2"),
    ]
    given = PlainBuilder.new(history.last).messages(history[0..2]).build
    plain_parts(given).should eq(["s", "q", "a", "q2"])

    # An empty conversation is a request error, classified as one (upstream
    # `EncodeError::request`, the port's `ProviderError.request`).
    empty = PlainRequest.new([] of Crig::Completion::Message)
    error = expect_raises(Crig::ProviderError) do
      empty.validate_message_content
    end
    error.kind.request?.should be_true
  end
end
