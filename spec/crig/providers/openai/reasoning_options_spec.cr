require "../../../spec_helper"

describe "OpenAI Responses reasoning options" do
  it "preserves max effort and pro mode from request parameters" do
    parameters = Crig::Providers::OpenAI::AdditionalParameters.from_json_value(JSON.parse(%({
      "reasoning":{"effort":"max","mode":"pro"}
    })))

    parameters.to_json_value["reasoning"].to_json.should eq(%({"effort":"max","mode":"pro"}))
  end

  it "serializes each documented reasoning context" do
    {
      Crig::Providers::OpenAI::ReasoningContext::Auto        => "auto",
      Crig::Providers::OpenAI::ReasoningContext::AllTurns    => "all_turns",
      Crig::Providers::OpenAI::ReasoningContext::CurrentTurn => "current_turn",
    }.each do |context, wire|
      Crig::Providers::OpenAI::Reasoning.new.with_context(context)
        .to_json_value
        .to_json
        .should eq(%({"context":#{wire.to_json}}))
    end
  end

  it "omits unset options while composing every configured option" do
    Crig::Providers::OpenAI::Reasoning.new
      .with_mode(Crig::Providers::OpenAI::ReasoningMode::Pro)
      .to_json_value
      .to_json
      .should eq(%({"mode":"pro"}))

    Crig::Providers::OpenAI::Reasoning.new
      .with_effort(Crig::Providers::OpenAI::ReasoningEffort::Max)
      .with_mode(Crig::Providers::OpenAI::ReasoningMode::Pro)
      .with_context(Crig::Providers::OpenAI::ReasoningContext::CurrentTurn)
      .with_summary_level(Crig::Providers::OpenAI::ReasoningSummaryLevel::Detailed)
      .to_json_value
      .to_json
      .should eq(%({"effort":"max","mode":"pro","context":"current_turn","summary":"detailed"}))
  end
end
