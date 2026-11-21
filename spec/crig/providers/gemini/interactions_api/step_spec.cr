require "../../../../spec_helper"

# The step protocol of Gemini's Interactions wire (upstream
# `providers/gemini/interactions_api/tests.rs`, #2538): a history message
# converts to ordered `Step`s, with calls, results and thoughts as steps of
# their own and adjacent text grouped under one step of the message's kind, so
# a transcript replayed to the wire is the vocabulary the wire itself emits.
private def step_kind_name(step : Crig::Providers::Gemini::Interactions::Step) : String
  case step.kind
  in .user_input?      then "user_input"
  in .model_output?    then "model_output"
  in .thought?         then "thought"
  in .function_call?   then "function_call"
  in .function_result? then "function_result"
  in .code_execution_call?,
     .code_execution_result?,
     .url_context_call?,
     .url_context_result?,
     .google_search_call?,
     .google_search_result?,
     .mcp_server_tool_call?,
     .mcp_server_tool_result?,
     .file_search_result? then "other"
  end
end

describe Crig::Providers::Gemini::Interactions::Step do
  it "round trips a thought summary with its type" do
    reasoning = Crig::Completion::AssistantContent.sealed_reasoning(
      Crig::Completion::Reasoning.new_with_signature("add them", "sig").sealed("gcp.gemini"),
    )
    content = Crig::Providers::Gemini::Interactions::Content.from_assistant_content(reasoning)
    wire = JSON.parse(content.to_json)

    wire.should eq(JSON.parse(%({
      "type": "thought",
      "signature": "sig",
      "summary": [{ "type": "text", "text": "add them" }]
    })))

    back = Crig::Providers::Gemini::Interactions::Content.from_json(wire.to_json)
    back.kind.thought?.should be_true
  end

  it "round trips a signature-only thought without a summary" do
    reasoning = Crig::Completion::AssistantContent.sealed_reasoning(
      Crig::Completion::Reasoning.new_with_signature("", "sig").sealed("gcp.gemini"),
    )
    content = Crig::Providers::Gemini::Interactions::Content.from_assistant_content(reasoning)

    # An empty summary item is refused by the API ("Request contains an invalid
    # argument"), so a signature with no text states no summary at all.
    JSON.parse(content.to_json).should eq(JSON.parse(%({ "type": "thought", "signature": "sig" })))
  end

  it "refuses reasoning another service issued" do
    reasoning = Crig::Completion::AssistantContent.sealed_reasoning(
      Crig::Completion::Reasoning.new_with_signature("elsewhere", "sig").sealed("other.service"),
    )

    expect_raises(Crig::Completion::MessageError, /another service issued/) do
      Crig::Providers::Gemini::Interactions::Content.from_assistant_content(reasoning)
    end
  end

  it "makes a tool round trip top-level steps" do
    call = Crig::Completion::AssistantContent.tool_call_with_call_id(
      "fc_1",
      "fc_1",
      "add",
      JSON.parse(%({"x": 17, "y": 25})),
    )
    assistant = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      [
        Crig::Completion::AssistantContent.sealed_reasoning(
          Crig::Completion::Reasoning.new_with_signature("", "sig").sealed("gcp.gemini"),
        ).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        Crig::Completion::AssistantContent.text("Adding.").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        call.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
      ],
    )
    result = Crig::Completion::Message.user(
      Crig::Completion::UserContent.new(
        Crig::Completion::UserContent::Kind::ToolResult,
        tool_result: Crig::Completion::ToolResult.new(
          "fc_1",
          "add",
          [Crig::Completion::ToolResultContent.json(JSON.parse(%({"sum": 42})))],
        ),
      ),
    )

    body = Crig::Providers::Gemini::Interactions.create_request_body(
      "gemini-2.5-flash",
      Crig::Completion::Request::CompletionRequest.new(
        chat_history: [
          Crig::Completion::Message.user("Add 17 and 25."),
          assistant,
          result,
        ],
      ),
      nil,
    )

    steps = body.input.steps.not_nil!
    steps.map { |step| step_kind_name(step) }.should eq(
      ["user_input", "thought", "model_output", "function_call", "function_result"],
    )
    # The thought, the call and the result are steps of their own on the wire,
    # not items nested in a `model_output`/`user_input` step.
    steps[1].item.not_nil!.kind.thought?.should be_true
    steps[3].item.not_nil!.kind.function_call?.should be_true
    steps[4].item.not_nil!.kind.function_result?.should be_true
    JSON.parse(body.to_json)["input"].as_a.size.should eq(5)
  end

  it "walks a whole interaction's steps for its outputs" do
    interaction = Crig::Providers::Gemini::Interactions::Interaction.from_json(%({
      "id":"interaction-1",
      "steps":[
        {"type":"thought","signature":"signature-1"},
        {"type":"model_output","content":[{"type":"text","text":"one"},{"type":"text","text":"two"}]}
      ]
    }))

    contents = interaction.output_contents
    contents.map(&.kind.to_s).should eq(["Thought", "Text", "Text"])
    # An input step contributes nothing to the outputs.
    Crig::Providers::Gemini::Interactions::Step.user_input(
      [Crig::Providers::Gemini::Interactions::Content.text(
        Crig::Providers::Gemini::Interactions::TextContent.new("prompt")
      )],
    ).output_contents.should be_empty
  end
end
