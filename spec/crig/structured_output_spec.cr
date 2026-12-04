require "../spec_helper"

# The model-facing structured-output policy (upstream `structured_output.rs`):
# the synthetic output tool's name and description, the instructions and
# reprompts the model sees, and the required-field check on an answer.
describe Crig::StructuredOutput do
  it "names the output tool and numbers a name already taken" do
    Crig::StructuredOutput::OUTPUT_TOOL_NAME.should eq("final_result")

    Crig::StructuredOutput.output_tool_name { |_name| false }.should eq("final_result")
    Crig::StructuredOutput.output_tool_name { |name| name == "final_result" }.should eq("final_result_1")
    Crig::StructuredOutput.output_tool_name { |name| name.in?("final_result", "final_result_1") }
      .should eq("final_result_2")
  end

  it "states the output tool and the instructions it carries" do
    Crig::StructuredOutput::OUTPUT_TOOL_DESCRIPTION.should eq(
      "Call this tool exactly once with your final answer when you are done. " \
      "Its arguments are the structured result and must satisfy the output schema.")
    Crig::StructuredOutput::AUGMENTATION_SEPARATOR.should eq("\n\n")

    Crig::StructuredOutput.output_tool_augmentation("final_result_1").should eq(
      "When you have gathered enough information to answer, call the `final_result_1` tool " \
      "exactly once with your final answer. Its arguments are the structured result and " \
      "must satisfy the required schema. Do not return the final answer as plain text.")

    schema = Crig::JSONUtils.to_canonical_string(
      JSON.parse(%({"type":"object","required":["title"]})))
    Crig::StructuredOutput.prompted_augmentation(schema).should eq(
      "Respond with ONLY a single JSON object that conforms to this JSON Schema. " \
      "Do not include any prose, explanation, or markdown code fences.\n#{schema}")
  end

  it "reprompts a text answer and a call that lacked required fields" do
    Crig::StructuredOutput.reprompt_text_answer("final_result").should eq(
      "Provide your final answer by calling the `final_result` tool with the structured " \
      "result as its arguments, not as plain text.")

    Crig::StructuredOutput.reprompt_missing_fields("final_result", ["summary"]).should eq(
      "The `final_result` arguments were missing required field(s): summary. " \
      "Call `final_result` again with every required field.")
    Crig::StructuredOutput.reprompt_missing_fields("final_result", ["summary", "title"])
      .should contain("summary, title")
  end

  it "permits the output tool under every choice but none and a foreign specific set" do
    Crig::StructuredOutput.output_tool_callable(nil, "final_result").should be_true
    Crig::StructuredOutput.output_tool_callable(
      Crig::Completion::ToolChoice.auto, "final_result").should be_true
    Crig::StructuredOutput.output_tool_callable(
      Crig::Completion::ToolChoice.required, "final_result").should be_true
    Crig::StructuredOutput.output_tool_callable(
      Crig::Completion::ToolChoice.none, "final_result").should be_false
    Crig::StructuredOutput.output_tool_callable(
      Crig::Completion::ToolChoice.specific(["final_result"]), "final_result").should be_true
    Crig::StructuredOutput.output_tool_callable(
      Crig::Completion::ToolChoice.specific(["add"]), "final_result").should be_false
  end

  it "reports the top-level required fields an answer lacks, in schema order" do
    schema = JSON.parse(
      %({"type":"object","properties":{"summary":{"type":"string"},"title":{"type":"string"}},"required":["summary","title"]}))

    Crig::StructuredOutput.missing_required_fields(schema, JSON.parse(%({"title":"done"})))
      .should eq(["summary"])
    Crig::StructuredOutput.missing_required_fields(
      schema, JSON.parse(%({"title":"done","summary":"ok"}))).should be_empty

    # A non-object argument lacks every required field.
    Crig::StructuredOutput.missing_required_fields(schema, JSON.parse(%("text")))
      .should eq(["summary", "title"])

    # A schema without `required` demands nothing.
    Crig::StructuredOutput.missing_required_fields(
      JSON.parse(%({"type":"object"})), JSON.parse(%({}))).should be_empty
  end

  it "checks a text answer against the schema's required fields" do
    schema = JSON.parse(%({"type":"object","required":["summary"]}))

    Crig::StructuredOutput.text_satisfies_schema(schema, %(  {"summary":"ok"}  )).should be_true
    Crig::StructuredOutput.text_satisfies_schema(schema, %({"title":"done"})).should be_false
    Crig::StructuredOutput.text_satisfies_schema(schema, "not json").should be_false

    # Without a schema any JSON passes, and still nothing else.
    Crig::StructuredOutput.text_satisfies_schema(nil, %({"anything":true})).should be_true
    Crig::StructuredOutput.text_satisfies_schema(nil, "plain text").should be_false
  end
end
