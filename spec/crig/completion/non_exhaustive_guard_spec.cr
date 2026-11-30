require "../../spec_helper"

# Upstream marks the enums it expects to grow `#[non_exhaustive]` (v0.44 #2735).
# Crystal cannot hold that attribute; its exhaustive `case … in` over an enum is
# the guard instead — a new member fails to compile at every consumer, and the
# compiler rejects an `else` arm on such a case. What the compiler cannot state is
# the *set* the port means to carry, so this spec walks each marked enum: adding a
# member fails here until the port decides its spelling and its consumers.
describe "the non-exhaustive guard (v0.44 #2735)" do
  it "walks every finish reason kind" do
    members = Crig::Completion::FinishReason::Kind.values.map(&.to_s).sort
    members.should eq(["ContentFilter", "Length", "Other", "Stop", "ToolCalls"])

    # Each member's wire spelling. A kind without one cannot be encoded, which is
    # why the compiler's exhaustiveness is the guard here.
    spellings = {
      "Stop"          => "stop",
      "Length"        => "length",
      "ToolCalls"     => "tool_calls",
      "ContentFilter" => "content_filter",
      "Other"         => "other",
    }
    encodings = {
      "Stop"          => %("stop"),
      "Length"        => %("length"),
      "ToolCalls"     => %("tool_calls"),
      "ContentFilter" => %("content_filter"),
      "Other"         => %({"other":"other"}),
    }
    members.each do |member|
      reason = Crig::Completion::FinishReason.from_wire(spellings[member])
      reason.kind.to_s.should eq(member)
      reason.to_wire.should eq(spellings[member])
      reason.to_json.should eq(encodings[member])
    end
  end

  it "walks every body rewrite a dialect can ask for" do
    members = Crig::Providers::OpenAI::Wire::Chat::BodyRewrite.values.map(&.to_s).sort

    # `prepare` and `finalize_body` match on this exhaustively, so every dialect
    # that asks for one of these must find an arm there.
    members.should eq([
      "DeepSeek",
      "GroqCompoundTools",
      "HuggingFaceRouter",
      "Hyperbolic",
      "LlamaCpp",
      "Mira",
      "Mistral",
      "Moonshot",
      "None",
      "Ollama",
      "OpenRouter",
      "Perplexity",
    ])
  end
end
