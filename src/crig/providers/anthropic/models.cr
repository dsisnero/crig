module Crig::Providers::Anthropic
  PROVIDER_NAME     = "anthropic"
  CLAUDE_FABLE_5_1  = "claude-fable-5-1"
  CLAUDE_FABLE_5    = "claude-fable-5"
  CLAUDE_OPUS_5_5   = "claude-opus-5-5"
  CLAUDE_OPUS_5     = "claude-opus-5"
  CLAUDE_SONNET_5_5 = "claude-sonnet-5-5"
  CLAUDE_SONNET_5   = "claude-sonnet-5"
  CLAUDE_OPUS_4_6   = "claude-opus-4-6"
  CLAUDE_OPUS_4_7   = "claude-opus-4-7"
  CLAUDE_OPUS_4_8   = "claude-opus-4-8"
  CLAUDE_SONNET_4_6 = "claude-sonnet-4-6"
  CLAUDE_HAIKU_4_5  = "claude-haiku-4-5"

  def self.spec(model : String) : Crig::Catalog::ModelSpec?
    Crig::Catalog::Catalog.lookup_snapshot(Wire::Dialects::ANTHROPIC.name, model)
  end

  def self.claude_spec(model : String) : Crig::Catalog::ModelSpec?
    served = model.rpartition("anthropic.")[2] || model
    served = served.lchop("anthropic/").split("-v1:").first
    spec(served.gsub('.', '-'))
  end

  def self.default_max_tokens_for_model(model : String) : Int32?
    if row = spec(model)
      row.max_output_tokens
    elsif {"claude-opus-4", "claude-sonnet-4", "claude-haiku-4-5"}.any? { |prefix| model.starts_with?(prefix) }
      64_000
    end
  end

  def self.takes_mid_conversation_system?(model : String) : Bool
    spec(model).try(&.compat.mid_conversation_system?) || false
  end

  def self.rejects_forced_tool_choice?(model : String) : Bool
    spec(model).try(&.compat.rejects_forced_tool_choice?) || false
  end
end
