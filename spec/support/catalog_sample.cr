# The models.dev-style sample `catalog/tests.rs` builds its cells on (upstream
# v0.44.0): two providers named by their models.dev keys (`google`,
# `amazon-bedrock`) so `Catalog.vendor_of` is exercised, one provider named by
# its rig vendor (`anthropic`), one provider one of whose models is
# catalog-only, and one provider rig does not serve at all.
module Crig
  module CatalogSample
    JSON = <<-JSON
      {
        "anthropic": {"name": "Anthropic", "models": {
          "claude-x": {
            "name": "Claude X",
            "reasoning": true,
            "reasoning_options": [
              {"type": "effort", "values": ["low", "medium", "high", "max"]},
              {"type": "budget_tokens", "min": 1024}
            ],
            "tool_call": true,
            "modalities": {"input": ["text", "image", "pdf"], "output": ["text"]},
            "limit": {"context": 200000, "output": 64000},
            "cost": {"input": 3, "output": 15, "cache_read": 0.3},
            "rig": {"reasoning_default": "high", "cache": ["none", "short", "long"], "adaptive_thinking": true}
          }
        }},
        "google": {"models": {
          "gemini-x": {"reasoning": true, "reasoning_options": [{"type": "toggle"}, {"type": "budget_tokens", "min": 0, "max": 24576}], "status": "deprecated"}
        }},
        "groq": {"models": {
          "qwen-x": {"reasoning": true, "reasoning_options": [{"type": "effort", "values": ["none", "default", "low", "high"]}]}
        }},
        "amazon-bedrock": {"models": {"us.anthropic.claude-x-v1:0": {"name": "Claude X"}}},
        "a-provider-rig-does-not-serve": {"models": {"m": {"name": "M"}}}
      }
      JSON
  end
end
