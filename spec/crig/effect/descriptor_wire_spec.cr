require "../../spec_helper"

# What a registered handler advertises about itself (upstream
# `effect::FamilyDescriptor` and `effect::HandlerDescriptor`, #2538). The family
# descriptor is tagged `family` with a named field per variant; the handler
# descriptor is a plain object whose `layers` are omitted when empty.
private alias FamilyDescriptor = Crig::Effect::FamilyDescriptor
private alias HandlerDescriptor = Crig::Effect::HandlerDescriptor
private alias EffectFamily = Crig::Effect::EffectFamily
private alias HandlerKey = Crig::Effect::HandlerKey
private alias EmbedModality = Crig::Effect::EmbedModality
private alias ToolEmbeddingDescriptor = Crig::Effect::ToolEmbeddingDescriptor
private alias ModelRef = Crig::Completion::ModelRef
private alias ProviderCapabilities = Crig::Completion::ProviderCapabilities

describe "a family descriptor's wire form" do
  it "writes a completion model with its capabilities" do
    descriptor = FamilyDescriptor.completion(
      ModelRef.new("gpt-4.1-nano"),
      ProviderCapabilities.new.with_native_output_tool_composition(true),
    )

    descriptor.to_json.should eq(
      %({"family":"completion","model":"gpt-4.1-nano",) +
      %("capabilities":{"composes_native_output_with_tools":true}}),
    )
  end

  it "writes a tool with and without its embedding" do
    plain = FamilyDescriptor.tool("add", "Adds numbers", JSON.parse(%({"type":"object"})))
    plain.to_json.should eq(
      %({"family":"tool","name":"add","description":"Adds numbers",) +
      %("parameters":{"type":"object"}}),
    )

    embedded = FamilyDescriptor.tool(
      "add",
      "Adds numbers",
      JSON.parse(%({"type":"object"})),
      ToolEmbeddingDescriptor.new(JSON.parse(%({"unit":"math"})), ["adds two numbers"]),
    )
    embedded.to_json.should eq(
      %({"family":"tool","name":"add","description":"Adds numbers",) +
      %("parameters":{"type":"object"},) +
      %("embedding":{"context":{"unit":"math"},"embedding_docs":["adds two numbers"]}}),
    )
  end

  it "writes an embedding model with and without its dimension" do
    FamilyDescriptor.embed("bge-small", 32, EmbedModality::Text, dims: 512).to_json.should eq(
      %({"family":"embed","model":"bge-small","dims":512,) +
      %("max_documents":32,"modality":"text"}),
    )

    # `dims` is the one field a family omits when it has none.
    FamilyDescriptor.embed("bge-small", 32, EmbedModality::Image).to_json.should eq(
      %({"family":"embed","model":"bge-small","max_documents":32,"modality":"image"}),
    )
  end

  it "writes the families that carry no field at all" do
    FamilyDescriptor.rerank("bge-rerank", 8).to_json.should eq(
      %({"family":"rerank","model":"bge-rerank","max_documents":8}),
    )
    FamilyDescriptor.memory.to_json.should eq(%({"family":"memory"}))
    FamilyDescriptor.retrieve.to_json.should eq(%({"family":"retrieve"}))
    FamilyDescriptor.custom("host:tick").to_json.should eq(
      %({"family":"custom","kind":"host:tick"}),
    )
  end

  it "round-trips every variant and reads its family back" do
    descriptors = [
      FamilyDescriptor.completion(ModelRef.new("gpt-4.1-nano"), ProviderCapabilities.new),
      FamilyDescriptor.tool("add", "Adds numbers", JSON.parse(%({"type":"object"}))),
      FamilyDescriptor.embed("bge-small", 32, EmbedModality::Text, dims: 512),
      FamilyDescriptor.rerank("bge-rerank", 8),
      FamilyDescriptor.memory,
      FamilyDescriptor.retrieve,
      FamilyDescriptor.custom("host:tick"),
    ]

    descriptors.each do |descriptor|
      restored = FamilyDescriptor.from_json(descriptor.to_json)
      restored.family.should eq(descriptor.family)
      restored.to_json.should eq(descriptor.to_json)
    end
  end

  it "omits a false forced-tool-choice rejection" do
    # The capability's own serde: `composes_native_output_with_tools` is always
    # written, `rejects_forced_tool_choice` only when true.
    ProviderCapabilities.new.to_json.should eq(
      %({"composes_native_output_with_tools":false}),
    )
    ProviderCapabilities.new.with_forced_tool_choice_rejected(true).to_json.should eq(
      %({"composes_native_output_with_tools":false,"rejects_forced_tool_choice":true}),
    )
  end

  it "refuses a family tag it does not know" do
    expect_raises(Exception) do
      FamilyDescriptor.from_json(%({"family":"teleport"}))
    end
  end
end

describe "a handler descriptor's wire form" do
  it "writes its key and family, omitting empty layers" do
    descriptor = HandlerDescriptor.new(
      HandlerKey.from("tool:add"),
      FamilyDescriptor.tool("add", "Adds numbers", JSON.parse(%({"type":"object"}))),
    )

    descriptor.to_json.should eq(
      %({"key":"tool:add","family":{"family":"tool","name":"add",) +
      %("description":"Adds numbers","parameters":{"type":"object"}}}),
    )
  end

  it "writes its layer stack, outermost first, and reads it back" do
    descriptor = HandlerDescriptor.new(
      HandlerKey.from("model:gpt"),
      FamilyDescriptor.completion(ModelRef.new("gpt"), ProviderCapabilities.new),
      ["audit", "log"],
    )

    payload = JSON.parse(descriptor.to_json)
    payload["layers"].should eq(JSON.parse(%(["audit","log"])))

    restored = HandlerDescriptor.from_json(descriptor.to_json)
    restored.key.should eq(descriptor.key)
    restored.layers.should eq(["audit", "log"])
    restored.family.to_json.should eq(descriptor.family.to_json)

    # A handler without layers omits the key entirely.
    plain = HandlerDescriptor.new(
      HandlerKey.from("memory"),
      FamilyDescriptor.memory,
    )
    JSON.parse(plain.to_json).as_h.has_key?("layers").should be_false
    HandlerDescriptor.from_json(plain.to_json).layers.should be_empty
  end
end
