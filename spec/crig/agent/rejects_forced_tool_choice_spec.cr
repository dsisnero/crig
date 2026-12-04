require "../../spec_helper"

# A model whose capability flags the test controls directly.
class UnforceOutputToolModel
  include Crig::Completion::CompletionModel

  def initialize(@native : Bool, @rejects : Bool)
  end

  def completion(request : Crig::Completion::Request::CompletionRequest)
    raise "unused"
  end

  def stream(request : Crig::Completion::Request::CompletionRequest)
    raise "unused"
  end

  def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
    Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt)
  end

  def composes_native_output_with_tools? : Bool
    @native
  end

  def rejects_forced_tool_choice? : Bool
    @rejects
  end
end

private def prepare_unforced(model, choice, committed_output_tool = "final_result")
  Crig::PreparedCompletionRequest(typeof(model)).build(
    model,
    Crig::Completion::Message.user("hi"),
    [] of Crig::Completion::Message,
    nil,
    [] of Crig::Completion::Request::Document,
    nil,
    nil,
    nil,
    choice,
    [] of Crig::Completion::ToolDefinition,
    JSON.parse(%({"type":"object","properties":{}})),
    Crig::OutputMode::Auto,
    committed_output_tool,
    nil,
  )
end

describe "unforcing a rejected tool choice (upstream #2632)" do
  it "drops the force and points at native output when the wire composes it" do
    model = UnforceOutputToolModel.new(native: true, rejects: true)
    prepared = prepare_unforced(model, Crig::Completion::ToolChoice.required)

    prepared.builder.tool_choice.should be_nil
    prepared.output_tool_name.should be_nil
    prepared.builder.preamble.to_s.should contain("`final_result` tool is not available for this model")
    prepared.builder.preamble.to_s.should contain("Reply with only the JSON object")
  end

  it "keeps the output tool at auto for a wire that does not compose native output" do
    model = UnforceOutputToolModel.new(native: false, rejects: true)
    prepared = prepare_unforced(model, Crig::Completion::ToolChoice.required)

    prepared.builder.tool_choice.should be_nil
    prepared.output_tool_name.should eq("final_result")
    prepared.builder.preamble.to_s.should contain("Call the `final_result` tool with your answer instead of replying in text")
  end

  it "unforces a specific choice too" do
    model = UnforceOutputToolModel.new(native: true, rejects: true)
    prepared = prepare_unforced(model, Crig::Completion::ToolChoice.specific(["final_result"]))

    prepared.builder.tool_choice.should be_nil
    prepared.builder.preamble.to_s.should contain("not available for this model")
  end

  it "leaves a model that accepts a forced choice alone" do
    model = UnforceOutputToolModel.new(native: true, rejects: false)
    prepared = prepare_unforced(model, Crig::Completion::ToolChoice.required)

    prepared.builder.tool_choice.try(&.required?).should be_true
    # Tool mode still tells the model how to answer through the output tool.
    prepared.builder.preamble.should eq(
      Crig::StructuredOutput.output_tool_augmentation("final_result"))
  end

  it "leaves a caller's own forced choice alone when rig is not forcing the output tool" do
    model = UnforceOutputToolModel.new(native: true, rejects: true)
    tool = Crig::Completion::ToolDefinition.new("lookup", "look", JSON.parse(%({"type":"object"})))
    prepared = Crig::PreparedCompletionRequest(typeof(model)).build(
      model,
      Crig::Completion::Message.user("hi"),
      [] of Crig::Completion::Message,
      nil,
      [] of Crig::Completion::Request::Document,
      nil,
      nil,
      nil,
      Crig::Completion::ToolChoice.specific(["lookup"]),
      [tool],
      JSON.parse(%({"type":"object","properties":{}})),
      Crig::OutputMode::Auto,
      nil,
      nil,
    )

    prepared.builder.tool_choice.try(&.specific?).should be_true
    prepared.builder.preamble.should be_nil
  end
end
