module Crig
  module Providers
    module OpenAI
      # Reasoning-issuer helpers shared by OpenAI-compatible gateways.
      # Mirrors upstream `providers/openai/wire.rs`.
      module Wire
        # Which Responses contract a dialect's endpoint speaks (upstream
        # `ResponsesContract`, #2538). The endpoint path and the instruction
        # placement are configuration rather than contract: OpenAI's contract
        # is served with all three placements.
        enum ResponsesContract
          # Standard Responses behavior.
          Openai
          # xAI's `/v1/responses`: a success may carry its error envelope as
          # the whole body, a finished call is published at
          # `output_item.done`, and native structured output does not compose
          # with tool calls.
          Xai
          # Always-streamed Codex responses with optional content type and
          # envelope fields: requests omit sampling controls, storage,
          # metadata and structured output.
          Codex
        end

        # The issuer of reasoning a gateway relays from `model` (`vendor/name`):
        # `anthropic` for Claude, whose thinking signatures Anthropic documents
        # as valid across its platforms; `<gateway>/<vendor>` for every other
        # family, whose signatures and ciphertext are bound to the gateway's
        # upstream account.
        def self.upstream_reasoning_issuer(gateway : String, model : String) : String
          vendor = model_vendor(model)
          vendor == "anthropic" ? vendor : "#{gateway}/#{vendor}"
        end

        def self.model_vendor(model : String) : String
          vendor = model.includes?('/') ? model.split('/', 2)[0] : model
          vendor.lchop('~')
        end

        # The reasoning issuers a request to `model` over `gateway` replays.
        #
        # A dialect that does not scope upstream (`upstream: false`) replays
        # only its own reasoning. A gateway that does replays the requested
        # model's family, plus reasoning stamped with the gateway alone, which
        # predates upstream issuers. A model under the gateway's own vendor
        # (`openrouter/auto`) or a preset (`@preset/name`) names no family, so
        # the turn may be served by any of them: it replays every family the
        # gateway relayed and Claude reasoning from any surface.
        def self.replay_reasoning_issuers(gateway : String, model : String, upstream : Bool) : Array(String)
          return [gateway] unless upstream

          if model.starts_with?('@') || model_vendor(model) == gateway
            return ["anthropic", "#{gateway}/", gateway]
          end

          [upstream_reasoning_issuer(gateway, model), gateway]
        end
      end
    end
  end
end
