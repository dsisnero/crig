require "../../spec_helper"

# What a handler answered (upstream `effect::Outcome`, #2538). Upstream tags the
# enum `outcome` with no `content` attribute, so a newtype variant's payload is
# **flattened** beside the tag and a struct variant carries a named field — and
# the answer names the family it belongs to.
private alias Outcome = Crig::Effect::Outcome
private alias EffectFamily = Crig::Effect::EffectFamily
private alias CompletionResponse = Crig::Completion::CompletionResponse

private def answered_completion : CompletionResponse(JSON::Any)
  CompletionResponse(JSON::Any).new(
    [Crig::Completion::AssistantContent.text("hi")],
    Crig::Completion::Usage.new,
    JSON.parse(%({})),
    provider: "mock",
  )
end

private def textual_embeddings : Crig::Effect::EmbedOutputs
  Crig::Effect::EmbedOutputs.texts(
    Crig::Embeddings::EmbeddingResponse.new(
      [Crig::Embeddings::Embedding.new("a", [0.5, 0.25] of Float64)],
      provider: "mock",
    ),
  )
end

describe "an outcome's wire form" do
  it "names the family each answer belongs to" do
    Outcome.completion(answered_completion).family.should eq(EffectFamily::Completion)
    Outcome.tool_result(Crig::Tool::ToolResult.success(Crig::Tool::ToolOutput.text("ok")))
      .family.should eq(EffectFamily::Tool)
    Outcome.embeddings(textual_embeddings).family.should eq(EffectFamily::Embed)
    Outcome.reranked(Crig::RerankResponse.new([Crig::RerankResult.new(0, 0.9, "d1")], provider: "mock"))
      .family.should eq(EffectFamily::Rerank)
    Outcome.memory(Crig::Effect::MemoryOutcome.cleared).family.should eq(EffectFamily::Memory)
    Outcome.documents(Crig::Effect::RetrievedDocuments.ids([{0.9, "d1"}]))
      .family.should eq(EffectFamily::Retrieve)
    Outcome.custom(JSON.parse(%({"ok":true}))).family.should eq(EffectFamily::Custom)
  end

  it "flattens a newtype payload beside the tag and names a struct variant's field" do
    # A newtype variant's payload is a map already, so the tag joins it; the two
    # struct variants nest theirs under the declared field name.
    Outcome.completion(answered_completion).to_json.should eq(
      %({"outcome":"completion","choice":[{"type":"text","text":"hi"}],"usage":{},) +
      %("message_id":null,"response_id":null,"finish_reason":null,) +
      %("origin":{"api":"mock","provider":"mock","model":""},"provider":"mock",) +
      %("model":null,"raw":{},"api":"mock"}),
    )

    Outcome.tool_result(
      Crig::Tool::ToolResult.success(Crig::Tool::ToolOutput.json(JSON.parse(%({"sum":3})))),
    ).to_json.should eq(
      %({"outcome":"tool_result","result":{"status":"success",) +
      %("value":[{"type":"json","value":{"sum":3}}]}}),
    )

    Outcome.custom(JSON.parse(%({"ok":true}))).to_json.should eq(
      %({"outcome":"custom","payload":{"ok":true}}),
    )
  end

  it "writes each flattener as one envelope, never nested under a wrapper" do
    embeddings = JSON.parse(Outcome.embeddings(textual_embeddings).to_json)
    embeddings["outcome"].as_s.should eq("embeddings")
    embeddings["modality"].as_s.should eq("texts")
    embeddings["response"]["embeddings"].as_a.size.should eq(1)
    embeddings.as_h.has_key?("value").should be_false

    reranked = JSON.parse(
      Outcome.reranked(Crig::RerankResponse.new([Crig::RerankResult.new(0, 0.9, "d1")], provider: "mock")).to_json,
    )
    reranked["outcome"].as_s.should eq("reranked")
    reranked["results"].as_a.size.should eq(1)
    reranked.as_h.has_key?("value").should be_false

    memory = JSON.parse(
      Outcome.memory(Crig::Effect::MemoryOutcome.loaded([Crig::Completion::Message.user("hi")])).to_json,
    )
    memory["outcome"].as_s.should eq("memory")
    memory["memory"].as_s.should eq("loaded")
    memory["messages"].as_a.size.should eq(1)

    documents = JSON.parse(
      Outcome.documents(Crig::Effect::RetrievedDocuments.scored([{0.9, "d1", JSON.parse(%({"text":"cat"}))}])).to_json,
    )
    documents["outcome"].as_s.should eq("documents")
    documents["retrieved"].as_s.should eq("scored")
    documents["results"].as_a.size.should eq(1)
  end

  it "round-trips every variant" do
    tool_error = Crig::Tool::ToolExecutionError.timeout("slow")
      .with_code("T1")
      .with_http_status(504)
      .with_model_feedback("try again")

    outcomes = [
      Outcome.completion(answered_completion),
      Outcome.tool_result(
        Crig::Tool::ToolResult.success(Crig::Tool::ToolOutput.json(JSON.parse(%({"sum":3})))),
      ),
      Outcome.tool_result(Crig::Tool::ToolResult.failed(tool_error)),
      Outcome.tool_result(Crig::Tool::ToolResult.failed(Crig::Tool::ToolExecutionError.refused("no"))),
      Outcome.tool_result(Crig::Tool::ToolResult.skipped("policy")),
      Outcome.embeddings(textual_embeddings),
      Outcome.reranked(Crig::RerankResponse.new([Crig::RerankResult.new(0, 0.9, "d1")], provider: "mock")),
      Outcome.memory(Crig::Effect::MemoryOutcome.loaded([Crig::Completion::Message.user("hi")])),
      Outcome.memory(Crig::Effect::MemoryOutcome.appended),
      Outcome.memory(Crig::Effect::MemoryOutcome.cleared),
      Outcome.documents(Crig::Effect::RetrievedDocuments.scored([{0.9, "d1", JSON.parse(%({"text":"cat"}))}])),
      Outcome.documents(Crig::Effect::RetrievedDocuments.ids([{0.9, "d1"}])),
      Outcome.custom(JSON.parse(%({"ok":true}))),
    ]

    outcomes.each do |outcome|
      json = outcome.to_json
      restored = Outcome.from_json(json)
      restored.family.should eq(outcome.family)
      restored.to_json.should eq(json)
    end
  end

  it "reads a completion's identifiers back, treating an empty one as absent" do
    payload = JSON.parse(
      %({"outcome":"completion","choice":[{"type":"text","text":"hi"}],"usage":{},) +
      %("message_id":"msg-1","response_id":"","finish_reason":null,"provider":"mock",) +
      %("model":"","raw":{"id":"msg-1"}}),
    )

    response = Outcome.from_json(payload.to_json).completion
    response.should_not be_nil
    completion = response.as(CompletionResponse(JSON::Any))
    completion.message_id.should eq("msg-1")
    # Upstream's `reported`: an empty identifier is no identifier.
    completion.response_id.should be_nil
    completion.model.should be_nil
    completion.provider.should eq("mock")
    completion.raw_response.should eq(JSON.parse(%({"id":"msg-1"})))
  end

  it "reconciles a stop reason with tool-call output on read-back" do
    payload = JSON.parse(
      %({"outcome":"completion","choice":[{"type":"toolcall","id":"c1",) +
      %("function":{"name":"lookup","arguments":{}}}],"usage":{},) +
      %("message_id":null,"response_id":null,) +
      %("finish_reason":"stop","provider":"mock","model":null,"raw":{}}),
    )

    completion = Outcome.from_json(payload.to_json).completion
    completion.should_not be_nil
    completion.as(CompletionResponse(JSON::Any)).finish_reason.try(&.kind.tool_calls?).should be_true
  end

  it "writes a provider's own finish spelling nested, and refuses an unknown bare one" do
    # A reason outside the normalized vocabulary is `Other(String)` upstream, so
    # it travels as `{"other": <provider spelling>}`; the bare string shape is
    # what a *provider* sends, and only the normalized names read back.
    response = CompletionResponse(JSON::Any).new(
      [] of Crig::Completion::AssistantContent,
      Crig::Completion::Usage.new,
      JSON.parse(%({})),
      finish_reason: Crig::Completion::FinishReason.new(
        Crig::Completion::FinishReason::Kind::Other,
        "ERROR_TOXIC",
      ),
      provider: "mock",
    )

    json = Outcome.completion(response).to_json
    JSON.parse(json)["finish_reason"].should eq(JSON.parse(%({"other":"ERROR_TOXIC"})))
    Outcome.from_json(json).to_json.should eq(json)

    expect_raises(JSON::ParseException) do
      Outcome.from_json(
        %({"outcome":"completion","choice":[],"usage":{},"message_id":null,) +
        %("response_id":null,"finish_reason":"ERROR_TOXIC","provider":"mock",) +
        %("model":null,"raw":{}}),
      )
    end
  end

  it "refuses an unknown outcome tag" do
    expect_raises(Exception) do
      Outcome.from_json(%({"outcome":"teleported"}))
    end
  end
end
