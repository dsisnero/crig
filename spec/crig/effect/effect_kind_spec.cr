require "../../spec_helper"

# One effect: what a handler is asked to do (upstream `effect::EffectKind`,
# #2538). Tagged `effect` with a named field per variant, and each kind names the
# family it belongs to, the label it is classified under, and whether it answers
# as a stream.
private alias EffectKind = Crig::Effect::EffectKind
private alias EffectFamily = Crig::Effect::EffectFamily
private alias EmbedInputs = Crig::Effect::EmbedInputs
private alias RerankRequest = Crig::Effect::RerankRequest
private alias MemoryOp = Crig::Effect::MemoryOp
private alias RetrieveQuery = Crig::Effect::RetrieveQuery

private def a_completion_request : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new([Crig::Completion::Message.user("hi")])
end

private def a_search : Crig::VectorSearchRequest
  Crig::VectorSearchRequest.new("cats", 3_u64)
end

describe "an effect kind" do
  it "round-trips every variant and names itself" do
    kinds = [
      {EffectKind.completion(a_completion_request, stream: true), "completion", EffectFamily::Completion, true},
      {EffectKind.completion(a_completion_request, stream: false), "completion", EffectFamily::Completion, false},
      {EffectKind.tool_call("add", %({"a":1})), "tool_call", EffectFamily::Tool, false},
      {EffectKind.embed(EmbedInputs.texts(["a"])), "embed", EffectFamily::Embed, false},
      {EffectKind.embed(EmbedInputs.images([Bytes[1, 2, 3]])), "embed", EffectFamily::Embed, false},
      {EffectKind.rerank(RerankRequest.new("q", ["a"])), "rerank", EffectFamily::Rerank, false},
      {EffectKind.memory(MemoryOp.load(Crig::ConversationId.from("c1"))), "memory", EffectFamily::Memory, false},
      {EffectKind.retrieve(RetrieveQuery.top_n(a_search)), "retrieve", EffectFamily::Retrieve, false},
      {EffectKind.retrieve(RetrieveQuery.top_n_ids(a_search)), "retrieve", EffectFamily::Retrieve, false},
      {EffectKind.custom("host:tick", JSON.parse(%({"frame":3}))), "host:tick", EffectFamily::Custom, false},
    ]

    kinds.each do |(kind, name, family, streams)|
      kind.name.should eq(name)
      kind.family.should eq(family)
      kind.streams?.should eq(streams)

      json = kind.to_json
      restored = EffectKind.from_json(json)
      restored.to_json.should eq(json)
    end
  end

  it "writes each variant under its own tag with a named field" do
    EffectKind.tool_call("add", %({"a":1})).to_json.should eq(
      %({"effect":"tool_call","name":"add","args":"{\\"a\\":1}"}),
    )

    EffectKind.retrieve(RetrieveQuery.top_n_ids(a_search)).to_json.should eq(
      %({"effect":"retrieve","query":{"query":"top_n_ids","req":{"query":"cats",) +
      %("samples":3,"threshold":null,"additional_params":null,"filter":null}}}),
    )
  end

  it "writes a custom effect's label as a plain string" do
    # Upstream: `custom_kind_label_is_a_plain_string_on_the_wire`.
    EffectKind.custom("host:tick", JSON.parse("1")).to_json.should eq(
      %({"effect":"custom","kind":"host:tick","payload":1}),
    )
  end

  it "reads a retrieve kind back through its nested query" do
    # Upstream: `retrieve_queries_round_trip`.
    RetrieveQuery::Kind.each do |form|
      query = form.top_n? ? RetrieveQuery.top_n(a_search) : RetrieveQuery.top_n_ids(a_search)
      kind = EffectKind.retrieve(query)

      restored = EffectKind.from_json(kind.to_json)
      restored.family.should eq(EffectFamily::Retrieve)
      restored.query.try(&.kind).should eq(form)
      restored.to_json.should eq(kind.to_json)
    end
  end

  it "refuses a tag it does not know, and a variant without its payload" do
    expect_raises(Exception) do
      EffectKind.from_json(%({"effect":"teleport"}))
    end

    # `stream` is required upstream: only a completion states it, and it is what
    # `#streams?` reads.
    expect_raises(Exception) do
      EffectKind.from_json(
        %({"effect":"completion","request":) + a_completion_request.to_json + "}",
      )
    end
  end
end
