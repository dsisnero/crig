require "../../../spec_helper"

module Crig::Providers::Gemini::Interactions
  # Shape taken verbatim from a committed cassette
  # (`interactions_api/basic_interaction_returns_id`). The API reports 222
  # thinking tokens beside input (14) and output (34); its own total, 270,
  # counts all three (upstream #2375).
  def self.recorded_interaction_usage_json : String
    %({
      "total_input_tokens": 14,
      "total_output_tokens": 34,
      "total_tokens": 270,
      "total_cached_tokens": 0,
      "total_thought_tokens": 222,
      "total_tool_use_tokens": 0
    })
  end

  describe InteractionsFields do
    it "maps thinking tokens as output and computes the normalized total" do
      usage = InteractionsFields.usage(JSON.parse(recorded_interaction_usage_json))

      usage.input_tokens.should eq(14)
      usage.output_tokens.should eq(34 + 222)
      usage.total_tokens.should eq(270)
      usage.reasoning_tokens.should eq(222)
    end

    it "maps cached tokens" do
      wire = InteractionsFields.usage(JSON.parse(%({
        "total_input_tokens":14,"total_output_tokens":34,"total_tokens":270,
        "total_cached_tokens":9000,"total_thought_tokens":222,"total_tool_use_tokens":0
      })))

      wire.cached_input_tokens.should eq(9_000)
    end

    it "maps tool-use tokens as input" do
      wire = InteractionsFields.usage(JSON.parse(%({
        "total_input_tokens":14,"total_output_tokens":34,"total_tokens":270,
        "total_cached_tokens":0,"total_thought_tokens":222,"total_tool_use_tokens":77
      })))

      usage = wire
      usage.tool_use_prompt_tokens.should eq(77)
      usage.input_tokens.should eq(14 + 77)
    end

    it "counts thinking and tool use in the total without a provider total" do
      wire = InteractionsFields.usage(JSON.parse(%({
        "total_input_tokens":14,"total_output_tokens":34,
        "total_tool_use_tokens":5,"total_thought_tokens":222
      })))

      wire.total_tokens.should eq(14 + 34 + 222 + 5)
    end

    it "still maps the older three-field shape" do
      wire = InteractionsFields.usage(JSON.parse(%({
        "total_input_tokens":3,"total_output_tokens":4,"total_tokens":7
      })))

      usage = wire
      usage.total_tokens.should eq(7)
      usage.reasoning_tokens.should be_nil
      usage.cached_input_tokens.should be_nil
    end
  end
end

# Pinned `interactions_api/streaming.rs::usage_of` reads `u64` counters through
# the shared lenient reader. A count past the signed range keeps its value; a
# component sum saturates at the unsigned maximum.
describe "Interactions full-width usage" do
  it "keeps a full-width count exact and saturates the component sums" do
    maximal = UInt64::MAX
    raw = Crig::JSONUtils.parse_full_width(
      %({"total_input_tokens":#{maximal - 1},"total_tool_use_tokens":5,"total_output_tokens":7,"total_thought_tokens":2,"total_cached_tokens":#{maximal - 2}})
    )
    usage = Crig::Providers::Gemini::Interactions::InteractionsFields.usage(raw)
    usage.input_tokens.should eq(maximal)
    usage.output_tokens.should eq(9)
    usage.total_tokens.should eq(maximal)
    usage.cached_input_tokens.should eq(maximal - 2)
    usage.tool_use_prompt_tokens.should eq(5)
    usage.reasoning_tokens.should eq(2)
  end
end
