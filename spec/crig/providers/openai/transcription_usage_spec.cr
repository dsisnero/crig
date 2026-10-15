require "../../../spec_helper"

# Ported from `providers/openai/transcription/tests.rs` (upstream #2385).
private def transcription_usage(body : String) : Crig::Providers::OpenAI::TranscriptionUsage?
  Crig::Providers::OpenAI::TranscriptionResponse.from_json(body).usage
end

private def normalized_transcription_usage(body : String) : Crig::Completion::Usage
  Crig::Providers::OpenAI::TranscriptionResponse.from_json(body).normalize.usage
end

describe "OpenAI transcription usage (v0.43)" do
  it "decodes both billing shapes and keeps unknown ones" do
    duration = transcription_usage(%({"text":"hi","usage":{"type":"duration","seconds":6}})).not_nil!
    duration.kind.duration?.should be_true
    duration.seconds.should eq(6.0)

    tokens = transcription_usage(%({"text":"hi","usage":{"type":"tokens","input_tokens":54,"input_token_details":{"audio_tokens":54,"text_tokens":0},"output_tokens":16,"total_tokens":70}})).not_nil!
    tokens.kind.tokens?.should be_true
    tokens.input_tokens.should eq(54)
    tokens.input_token_details.not_nil!.audio_tokens.should eq(54)
    tokens.input_token_details.not_nil!.text_tokens.should eq(0)
    tokens.output_tokens.should eq(16)
    tokens.total_tokens.should eq(70)

    # The breakdown is optional: a provider that omits it still decodes as a
    # token-billed turn rather than falling to the catch-all.
    no_details = transcription_usage(%({"text":"hi","usage":{"type":"tokens","input_tokens":54,"output_tokens":16,"total_tokens":70}})).not_nil!
    no_details.kind.tokens?.should be_true
    no_details.input_token_details.should be_nil
    no_details.total_tokens.should eq(70)

    # The tag decides, not which optional keys are present.
    tagged = transcription_usage(%({"text":"hi","usage":{"type":"tokens","seconds":6,"input_tokens":54,"output_tokens":16,"total_tokens":70}})).not_nil!
    tagged.kind.tokens?.should be_true
    tagged.total_tokens.should eq(70)

    transcription_usage(%({"text":"hi","usage":{"type":"credits","spent":3}})).not_nil!.kind.other?.should be_true
    transcription_usage(%({"text":"hi","usage":{"type":"tokens","input_tokens":54}})).not_nil!.kind.other?.should be_true

    transcription_usage(%({"text":"hi"})).should be_nil
    transcription_usage(%({"text":"hi","usage":null})).should be_nil
  end

  it "carries token billing and leaves duration billing empty" do
    tokens = normalized_transcription_usage(%({"text":"hi","usage":{"type":"tokens","input_tokens":54,"output_tokens":16,"total_tokens":70}}))
    tokens.input_tokens.should eq(54)
    tokens.output_tokens.should eq(16)
    tokens.total_tokens.should eq(70)

    duration = normalized_transcription_usage(%({"text":"hi","usage":{"type":"duration","seconds":6}}))
    duration.input_tokens.should be_nil
    duration.output_tokens.should be_nil
    duration.total_tokens.should be_nil
  end
end
