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

  describe InteractionUsage do
    it "maps thinking tokens as output and keeps the provider's total" do
      usage = InteractionUsage.from_json(recorded_interaction_usage_json).token_usage

      usage.input_tokens.should eq(14)
      usage.output_tokens.should eq(34 + 222)
      usage.total_tokens.should eq(270)
      usage.reasoning_tokens.should eq(222)
    end

    it "maps cached tokens" do
      wire = InteractionUsage.from_json(%({
        "total_input_tokens":14,"total_output_tokens":34,"total_tokens":270,
        "total_cached_tokens":9000,"total_thought_tokens":222,"total_tool_use_tokens":0
      }))

      wire.token_usage.cached_input_tokens.should eq(9_000)
    end

    it "maps tool-use tokens as input" do
      wire = InteractionUsage.from_json(%({
        "total_input_tokens":14,"total_output_tokens":34,"total_tokens":270,
        "total_cached_tokens":0,"total_thought_tokens":222,"total_tool_use_tokens":77
      }))

      usage = wire.token_usage
      usage.tool_use_prompt_tokens.should eq(77)
      usage.input_tokens.should eq(14 + 77)
    end

    it "counts thinking and tool use in the total without a provider total" do
      wire = InteractionUsage.from_json(%({
        "total_input_tokens":14,"total_output_tokens":34,
        "total_tool_use_tokens":5,"total_thought_tokens":222
      }))

      wire.token_usage.total_tokens.should eq(14 + 34 + 222 + 5)
    end

    it "still maps the older three-field shape" do
      wire = InteractionUsage.from_json(%({
        "total_input_tokens":3,"total_output_tokens":4,"total_tokens":7
      }))

      usage = wire.token_usage
      usage.total_tokens.should eq(7)
      usage.reasoning_tokens.should eq(0)
      usage.cached_input_tokens.should eq(0)
    end
  end
end
