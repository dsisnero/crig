require "../../spec_helper"

# Characterization of `telemetry::GenAiOperation` (`as_str`/`is_completion`/
# `implied_streaming`) from `telemetry/mod.rs` (upstream #2390, #2724).
describe Crig::Telemetry::GenAiOperation do
  it "spells each operation as the semantic-convention name" do
    {
      Crig::Telemetry::GenAiOperation::Chat                  => "chat",
      Crig::Telemetry::GenAiOperation::ChatStreaming         => "chat",
      Crig::Telemetry::GenAiOperation::GenerateContent       => "generate_content",
      Crig::Telemetry::GenAiOperation::Interactions          => "chat",
      Crig::Telemetry::GenAiOperation::InteractionsStreaming => "chat",
      Crig::Telemetry::GenAiOperation::Embeddings            => "embeddings",
      Crig::Telemetry::GenAiOperation::Rerank                => "rerank",
      Crig::Telemetry::GenAiOperation::Transcription         => "transcription",
      Crig::Telemetry::GenAiOperation::ImageGeneration       => "image_generation",
      Crig::Telemetry::GenAiOperation::AudioGeneration       => "audio_generation",
    }.each do |operation, name|
      operation.as_str.should eq(name)
    end
  end

  # The pin keeps the deprecated chat/interactions streaming variants: a
  # downstream runtime naming one reports the standard operation it maps to and
  # implies the delivery mode, instead of inventing a streaming operation.
  it "collapses the deprecated streaming variants into one chat operation" do
    chat_shaped = {
      Crig::Telemetry::GenAiOperation::Chat,
      Crig::Telemetry::GenAiOperation::ChatStreaming,
      Crig::Telemetry::GenAiOperation::Interactions,
      Crig::Telemetry::GenAiOperation::InteractionsStreaming,
    }
    chat_shaped.each { |operation| operation.as_str.should eq("chat") }

    names = Crig::Telemetry::GenAiOperation.values.map(&.as_str).uniq
    names.should eq(%w[chat generate_content embeddings rerank transcription image_generation audio_generation])
  end

  # `implied_streaming` is what tells the builder which delivery mode a
  # deprecated variant meant; every other operation states none, so a fresh
  # unary span records no `gen_ai.request.stream` at all.
  it "implies the stream flag only for the deprecated streaming variants" do
    {
      Crig::Telemetry::GenAiOperation::ChatStreaming         => true,
      Crig::Telemetry::GenAiOperation::InteractionsStreaming => true,
      Crig::Telemetry::GenAiOperation::Chat                  => nil,
      Crig::Telemetry::GenAiOperation::Interactions          => nil,
      Crig::Telemetry::GenAiOperation::GenerateContent       => nil,
      Crig::Telemetry::GenAiOperation::Embeddings            => nil,
      Crig::Telemetry::GenAiOperation::Rerank                => nil,
      Crig::Telemetry::GenAiOperation::Transcription         => nil,
      Crig::Telemetry::GenAiOperation::ImageGeneration       => nil,
      Crig::Telemetry::GenAiOperation::AudioGeneration       => nil,
    }.each do |operation, implied|
      operation.implied_streaming.should eq(implied)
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
