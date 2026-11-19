require "../../spec_helper"

# A completion request's wire form (upstream `completion::request::CompletionRequest`,
# #2538). Its serde is derived, so every field is written — null where absent —
# and the two shapes it carries have their own rules: a document's metadata is
# **flattened** into the document (`#[serde(flatten)]`), and a tool choice is the
# type's own externally tagged spelling rather than the provider encoding.
private alias CompletionRequest = Crig::Completion::Request::CompletionRequest
private alias ToolChoice = Crig::Completion::ToolChoice
private alias Document = Crig::Completion::Request::Document
private alias ToolDefinition = Crig::Completion::ToolDefinition

private def a_request : CompletionRequest
  CompletionRequest.new([Crig::Completion::Message.user("hi")])
end

describe "a completion request's wire form" do
  it "writes every field, null where absent" do
    a_request.to_json.should eq(
      %({"model":null,"chat_history":[{"role":"user",) +
      %("content":[{"type":"text","text":"hi"}]}],"documents":[],"tools":[],) +
      %("temperature":null,"max_tokens":null,"tool_choice":null,) +
      %("additional_params":null,"output_schema":null}),
    )
  end

  it "writes a populated request" do
    request = CompletionRequest.new(
      [Crig::Completion::Message.user("hi")],
      model: "gpt-4.1-nano",
      documents: [Document.new("doc-1", "first text", {"source" => "web"})],
      tools: [ToolDefinition.new("lookup", "Finds things", JSON.parse(%({"type":"object"})))],
      temperature: 0.5,
      max_tokens: 64_i64,
      tool_choice: ToolChoice.specific(["lookup"]),
      additional_params: JSON.parse(%({"top_k":3})),
      output_schema: JSON.parse(%({"type":"object"})),
    )

    request.to_json.should eq(
      %({"model":"gpt-4.1-nano","chat_history":[{"role":"user",) +
      %("content":[{"type":"text","text":"hi"}]}],) +
      %("documents":[{"id":"doc-1","text":"first text","source":"web"}],) +
      %("tools":[{"name":"lookup","description":"Finds things",) +
      %("parameters":{"type":"object"}}],) +
      %("temperature":0.5,"max_tokens":64,) +
      %("tool_choice":{"specific":{"function_names":["lookup"]}},) +
      %("additional_params":{"top_k":3},"output_schema":{"type":"object"}}),
    )
  end

  it "leaves the port's own fields off the wire" do
    request = CompletionRequest.new(
      [Crig::Completion::Message.user("hi")],
      preamble: "You are concise.",
      provider_tools: [Crig::Completion::Request::ProviderToolDefinition.new("web_search")],
    )

    payload = JSON.parse(request.to_json).as_h
    payload.has_key?("preamble").should be_false
    payload.has_key?("provider_tools").should be_false

    # Upstream has no wire field for them, so a read-back starts without them.
    restored = CompletionRequest.from_json(request.to_json)
    restored.preamble.should be_nil
    restored.provider_tools.should be_empty
  end

  it "reads a request back" do
    original = CompletionRequest.new(
      [Crig::Completion::Message.user("hi")],
      model: "gpt-4.1-nano",
      documents: [Document.new("doc-1", "first text", {"source" => "web"})],
      temperature: 0.5,
      max_tokens: 64_i64,
      tool_choice: ToolChoice.auto,
      additional_params: JSON.parse(%({"top_k":3})),
      output_schema: JSON.parse(%({"type":"object"})),
    )

    restored = CompletionRequest.from_json(original.to_json)
    restored.model.should eq("gpt-4.1-nano")
    restored.chat_history.size.should eq(1)
    restored.documents.first.additional_props.should eq({"source" => "web"})
    restored.temperature.should eq(0.5)
    restored.max_tokens.should eq(64_i64)
    restored.tool_choice.try(&.auto?).should be_true
    restored.additional_params.should eq(JSON.parse(%({"top_k":3})))
    restored.output_schema.should eq(JSON.parse(%({"type":"object"})))
    restored.to_json.should eq(original.to_json)
  end
end

describe "a request document's wire form" do
  it "flattens its metadata into the document" do
    Document.new("doc-1", "first text", {"source" => "web", "kind" => "page"}).to_json.should eq(
      %({"id":"doc-1","text":"first text","kind":"page","source":"web"}),
    )
  end

  it "reads metadata back, and a document without any" do
    restored = Document.from_json(%({"id":"doc-1","text":"first text","source":"web"}))
    restored.additional_props.should eq({"source" => "web"})

    plain = Document.from_json(%({"id":"doc-1","text":"first text"}))
    plain.additional_props.should be_empty
  end
end

describe "a tool choice's wire form" do
  it "writes the type's own spelling: a bare name, or specific under its tag" do
    ToolChoice.auto.to_json.should eq(%("auto"))
    ToolChoice.none.to_json.should eq(%("none"))
    ToolChoice.required.to_json.should eq(%("required"))
    ToolChoice.specific(["weather"]).to_json.should eq(
      %({"specific":{"function_names":["weather"]}}),
    )
  end

  it "reads the type's own spelling back" do
    ToolChoice.from_json(%("auto")).auto?.should be_true
    ToolChoice.from_json(%("none")).none?.should be_true
    ToolChoice.from_json(%("required")).required?.should be_true
    ToolChoice.from_json(%({"specific":{"function_names":["weather"]}}))
      .function_names.should eq(["weather"])
  end

  it "refuses a bare name outside the vocabulary" do
    expect_raises(Exception) do
      ToolChoice.from_json(%("sometimes"))
    end
  end

  it "keeps the provider encoding apart from the type's wire form" do
    # Three provider wires send this shape, so it stays — under its own name.
    encoding = JSON.build do |json|
      ToolChoice.specific(["weather"]).to_provider_json(json)
    end
    encoding.should eq(%({"type":"specific","function_names":["weather"]}))
  end
end
