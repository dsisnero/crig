require "./dialect"

module Crig
  module Providers
    module Anthropic
      module Wire
        # The registered Messages-format dialects (upstream
        # `providers/anthropic/wire.rs`, #2548). A dialect is looked up by name
        # when a stored configuration is reloaded, so every dialect a build
        # supports must appear in `all`.
        module Dialects
          # Anthropic itself: per-model output limits and constrained tool
          # schemas.
          ANTHROPIC = Dialect.new(
            name: "anthropic",
            base_url: "https://api.anthropic.com",
            api_key_env: "ANTHROPIC_API_KEY",
            base_url_env: "ANTHROPIC_BASE_URL",
            request_id_header: "request-id",
            quirks: Quirks.anthropic,
          )

          # Z.AI's Anthropic-format endpoint.
          ZAI = Dialect.compatible(
            "zai",
            "https://api.z.ai/api/anthropic",
            "ZAI_API_KEY",
            "ZAI_ANTHROPIC_API_BASE",
          )

          # MiniMax's Anthropic-format endpoint.
          MINIMAX = Dialect.compatible(
            "minimax",
            "https://api.minimax.io/anthropic",
            "MINIMAX_API_KEY",
            "MINIMAX_ANTHROPIC_API_BASE",
          )

          # Moonshot's Anthropic-format endpoint.
          MOONSHOT = Dialect.new(
            "moonshot",
            "https://api.moonshot.ai/anthropic",
            "MOONSHOT_API_KEY",
            "MOONSHOT_ANTHROPIC_API_BASE",
            "request-id",
            Quirks.new(MaxTokens.fixed(4_096), false, unsigned_thinking: true),
          )

          # Xiaomi MiMo's Anthropic-format endpoint. Its root already names the
          # version, which is why the recorded base URL ends in `/v1`.
          XIAOMIMIMO = Dialect.compatible(
            "xiaomimimo",
            "https://api.xiaomimimo.com/anthropic/v1",
            "XIAOMI_MIMO_API_KEY",
            "XIAOMI_MIMO_ANTHROPIC_API_BASE",
          )

          # The dialect named `name`, or nil when this build has no such
          # provider.
          def self.by_name(name : String) : Dialect?
            all.find { |dialect| dialect.name == name }
          end

          # Every Messages-format dialect this build knows, in declaration
          # order.
          def self.all : Array(Dialect)
            [ANTHROPIC, ZAI, MINIMAX, MOONSHOT, XIAOMIMIMO]
          end
        end
      end
    end
  end
end
