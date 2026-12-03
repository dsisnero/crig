module Crig::Providers::Anthropic
  # The extension's per-TTL creation counters, never a provider reply decoder.
  struct CacheCreation
    include JSON::Serializable
    getter ephemeral_5m_input_tokens : Int64 = 0_i64
    getter ephemeral_1h_input_tokens : Int64 = 0_i64

    def initialize(@ephemeral_5m_input_tokens : Int64 = 0_i64, @ephemeral_1h_input_tokens : Int64 = 0_i64)
    end
  end
end
