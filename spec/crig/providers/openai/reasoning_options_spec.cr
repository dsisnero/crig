require "../../../spec_helper"

# The Responses route's reasoning fields the extension sends (upstream
# `providers/openai/extension/responses.rs::ReasoningOptions`), and the request's
# own `reasoning` parameters, which the body passes through.
private def responses_reasoning_body(additional : JSON::Any?) : JSON::Any
  model = Crig::Providers::OpenAI::ResponsesCompletionModel.new(
    Crig::Providers::OpenAI::Client.new("test-key"), "gpt")
  builder = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Hi")
  builder = builder.additional_params(additional) if additional
  model.create_completion_request(builder.build)
end

describe "OpenAI Responses reasoning options" do
  it "preserves max effort and pro mode from request parameters" do
    body = responses_reasoning_body(JSON.parse(%({"reasoning":{"effort":"max","mode":"pro"}})))

    body["reasoning"].to_json.should eq(%({"effort":"max","mode":"pro"}))
  end

  it "serializes each documented reasoning context" do
    {
      Crig::Providers::OpenAI::ReasoningContext::Auto        => "auto",
      Crig::Providers::OpenAI::ReasoningContext::AllTurns    => "all_turns",
      Crig::Providers::OpenAI::ReasoningContext::CurrentTurn => "current_turn",
    }.each do |context, wire|
      Crig::Providers::OpenAI::ReasoningOptions.new.context(context)
        .to_json_value
        .to_json
        .should eq(%({"context":#{wire.to_json}}))
    end
  end

  it "omits unset options while composing every configured option" do
    Crig::Providers::OpenAI::ReasoningOptions.new
      .mode(Crig::Providers::OpenAI::ReasoningMode::Pro)
      .to_json_value
      .to_json
      .should eq(%({"mode":"pro"}))

    Crig::Providers::OpenAI::ReasoningOptions.new
      .mode(Crig::Providers::OpenAI::ReasoningMode::Pro)
      .context(Crig::Providers::OpenAI::ReasoningContext::CurrentTurn)
      .summary(Crig::Providers::OpenAI::ReasoningSummaryLevel::Detailed)
      .to_json_value
      .to_json
      .should eq(%({"summary":"detailed","mode":"pro","context":"current_turn"}))
  end
end
