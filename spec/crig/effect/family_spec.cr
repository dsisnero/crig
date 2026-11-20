require "../../spec_helper"

# The typed-registration vocabulary the family markers imply (upstream
# `effect/mod.rs`'s `Family`/`Served`/`Sealed` markers with `family::Completion` …
# and `family::Custom<E>`, plus `ToolCallRequest` and `CustomEffect`).
#
# **How the port states it.** Upstream seals a `Family` trait whose associated
# `Request`/`Answer` types move between a typed value and the wire, and names the
# seven in-tree families as zero-sized markers. Crystal has no type sealing, no
# associated types and no zero-sized marker carried in a type parameter, so the
# markers are **modules that name a family and answer its `wrap`/`unwrap`** over
# the `EffectKind`/`Outcome`/`EffectFamily` values that already landed, and a
# host's own effect is a class that includes `CustomEffect` and states its label,
# its answer decode and its wire form (see that module's doc). The three traits are
# recorded as divergences in `plans/v43.md`'s **Packaging decisions**.
private alias FamilyKind = Crig::Effect::EffectKind
private alias FamilyOutcome = Crig::Effect::Outcome
private alias FamilyValue = Crig::Effect::EffectFamily
private alias FamilyToolResult = Crig::Tool::ToolResult

# A host's own effect: a declared kind label, a declared answer, and a wire form.
private class FamilyAskUser
  include Crig::Effect::CustomEffect

  getter prompt : String

  def initialize(@prompt : String)
  end

  def self.kind : String
    "test:ask_user"
  end

  def self.decode_answer(payload : JSON::Any) : Object
    payload["text"].as_s
  end

  def to_json(json : JSON::Builder) : Nil
    json.object { json.field "prompt", @prompt }
  end
end

# A custom effect whose wire form cannot be written.
private class FamilyUnwritable
  include Crig::Effect::CustomEffect

  def self.kind : String
    "test:unwritable"
  end

  def self.decode_answer(payload : JSON::Any) : Object
    payload
  end

  def to_json(json : JSON::Builder) : Nil
    raise JSON::Error.new("no wire form")
  end
end

private def family_request : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    [Crig::Completion::Message.user("hi")],
    model: "mock",
  )
end

private def family_response : Crig::Completion::CompletionResponse(JSON::Any)
  Crig::Completion::CompletionResponse(JSON::Any).new(
    [Crig::Completion::AssistantContent.text("hi")],
    Crig::Completion::Usage.new,
    JSON.parse(%({})),
    provider: "mock",
  )
end

private def family_report(error : Crig::ProviderError) : Crig::ErrorReport
  error.report
end

describe "a family marker" do
  it "names its own family" do
    Crig::Effect::Family::Completion.family.should eq(FamilyValue::Completion)
    Crig::Effect::Family::Tool.family.should eq(FamilyValue::Tool)
    Crig::Effect::Family::Embed.family.should eq(FamilyValue::Embed)
    Crig::Effect::Family::Rerank.family.should eq(FamilyValue::Rerank)
    Crig::Effect::Family::Memory.family.should eq(FamilyValue::Memory)
    Crig::Effect::Family::Retrieve.family.should eq(FamilyValue::Retrieve)
    Crig::Effect::Family::Custom.family.should eq(FamilyValue::Custom)
    # A handler with no one family serves whatever its log holds.
    Crig::Effect::Family::Dynamic.family.should be_nil
  end

  it "wraps its request and unwraps its own outcome" do
    completion = Crig::Effect::Family::Completion.wrap(family_request)
    completion.family.should eq(FamilyValue::Completion)
    completion.stream?.should be_false
    unwrapped = Crig::Effect::Family::Completion.unwrap(
      FamilyOutcome.completion(family_response),
    ).as(Crig::Effect::Family::CompletionAnswer)
    unwrapped.choice.size.should eq(1)

    tool = Crig::Effect::Family::Tool.wrap(
      Crig::Effect::ToolCallRequest.new("add", %({"a":1})),
    )
    tool.family.should eq(FamilyValue::Tool)
    tool.tool_name.should eq("add")
    result = Crig::Effect::Family::Tool.unwrap(
      FamilyOutcome.tool_result(FamilyToolResult.success(Crig::Tool::ToolOutput.text("3"))),
    ).as(FamilyToolResult)
    result.output.as_text.should eq("3")
  end

  it "reports another family's outcome as a mismatch" do
    error = expect_raises(Crig::ProviderError) do
      Crig::Effect::Family::Completion.unwrap(FamilyOutcome.memory(Crig::Effect::MemoryOutcome.cleared))
    end
    report = family_report(error)
    report.kind.should eq(Crig::ErrorKind::Internal)
    report.message.should contain("expected a completion outcome")
    report.message.should contain("memory")
  end

  it "travels a host's custom effect as its declared kind and answer" do
    kind = Crig::Effect::Family::Custom.wrap(FamilyAskUser.new("name?"))
    kind.family.should eq(FamilyValue::Custom)
    kind.custom_kind.should eq(FamilyAskUser.kind)
    kind.payload.should eq(JSON.parse(%({"prompt":"name?"})))

    answer = Crig::Effect::Family::Custom.unwrap(
      FamilyAskUser,
      FamilyOutcome.custom(JSON.parse(%({"text":"Ada"}))),
    )
    answer.should eq("Ada")

    # A payload that is not the declared answer is the label's own failure.
    error = expect_raises(Crig::ProviderError) do
      Crig::Effect::Family::Custom.unwrap(FamilyAskUser, FamilyOutcome.custom(JSON.parse(%({"nope":1}))))
    end
    report = family_report(error)
    report.kind.should eq(Crig::ErrorKind::Internal)
    report.message.should contain(FamilyAskUser.kind)

    # Another family's outcome is a mismatch, not a decode failure.
    mismatch = expect_raises(Crig::ProviderError) do
      Crig::Effect::Family::Custom.unwrap(
        FamilyAskUser,
        FamilyOutcome.memory(Crig::Effect::MemoryOutcome.cleared),
      )
    end
    family_report(mismatch).message.should contain("expected a custom outcome")
  end

  it "refuses a custom effect that does not serialize, before dispatch" do
    error = expect_raises(Crig::ProviderError) do
      Crig::Effect::Family::Custom.wrap(FamilyUnwritable.new)
    end
    report = family_report(error)
    report.kind.should eq(Crig::ErrorKind::Request)
    report.message.should contain(FamilyUnwritable.kind)
    report.retryable?.should be_false
  end

  it "carries a tool call request as its name and raw arguments" do
    request = Crig::Effect::ToolCallRequest.new("add", %({"a":1}))
    request.name.should eq("add")
    request.args.should eq(%({"a":1}))
    # The wire form is the two fields, and it reads back.
    back = Crig::Effect::ToolCallRequest.from_json(request.to_json)
    back.should eq(request)
  end
end
