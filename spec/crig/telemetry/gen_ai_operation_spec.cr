require "../../spec_helper"

# Characterization of `telemetry::GenAiOperation` (`as_str`/`is_completion`)
# from `telemetry/mod.rs` (upstream #2390).
describe Crig::Telemetry::GenAiOperation do
  it "spells each operation as the semantic-convention name" do
    {
      Crig::Telemetry::GenAiOperation::Chat                  => "chat",
      Crig::Telemetry::GenAiOperation::ChatStreaming         => "chat_streaming",
      Crig::Telemetry::GenAiOperation::GenerateContent       => "generate_content",
      Crig::Telemetry::GenAiOperation::Interactions          => "interactions",
      Crig::Telemetry::GenAiOperation::InteractionsStreaming => "interactions_streaming",
      Crig::Telemetry::GenAiOperation::Embeddings            => "embeddings",
      Crig::Telemetry::GenAiOperation::Rerank                => "rerank",
      Crig::Telemetry::GenAiOperation::Transcription         => "transcription",
      Crig::Telemetry::GenAiOperation::ImageGeneration       => "image_generation",
      Crig::Telemetry::GenAiOperation::AudioGeneration       => "audio_generation",
    }.each do |operation, name|
      operation.as_str.should eq(name)
    end
  end

  it "classifies only the completion operations as completion" do
    {
      Crig::Telemetry::GenAiOperation::Chat,
      Crig::Telemetry::GenAiOperation::ChatStreaming,
      Crig::Telemetry::GenAiOperation::GenerateContent,
      Crig::Telemetry::GenAiOperation::Interactions,
      Crig::Telemetry::GenAiOperation::InteractionsStreaming,
    }.each { |operation| operation.completion?.should be_true }

    {
      Crig::Telemetry::GenAiOperation::Embeddings,
      Crig::Telemetry::GenAiOperation::Rerank,
      Crig::Telemetry::GenAiOperation::Transcription,
      Crig::Telemetry::GenAiOperation::ImageGeneration,
      Crig::Telemetry::GenAiOperation::AudioGeneration,
    }.each { |operation| operation.completion?.should be_false }
  end
end
