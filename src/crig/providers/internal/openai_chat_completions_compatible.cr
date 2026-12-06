module Crig
  module Providers
    module Internal
      module OpenAICompatible
        enum CompatibleFinishReason
          ToolCalls
          Other
        end

        # The finish reasons every Chat dialect shares (upstream
        # `compatible::CHAT_FINISHES`): OpenAI's own, the legacy
        # `function_call`, and the spellings compatible servers use for the
        # same endings (Mistral's `model_length`, vLLM's `eos`, the
        # Anthropic-style `end_turn`/`stop_sequence`).
        CHAT_FINISHES = [
          {"stop", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop)},
          {"end", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop)},
          {"eos", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop)},
          {"end_turn", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop)},
          {"stop_sequence", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop)},
          {"length", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Length)},
          {"max_tokens", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Length)},
          {"model_length", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Length)},
          {"tool_calls", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::ToolCalls)},
          {"function_call", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::ToolCalls)},
          {"content_filter", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::ContentFilter)},
        ]

        # The upstream providers' own reasons a gateway forwards beside its
        # normalized one, compared case-insensitively.
        NATIVE_FINISHES = [
          {"stop", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop)},
          {"end_turn", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop)},
          {"stop_sequence", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop)},
          {"complete", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop)},
          {"completed", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop)},
          {"length", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Length)},
          {"max_tokens", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Length)},
          {"max_output_tokens", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Length)},
          {"model_length", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Length)},
          {"tool_calls", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::ToolCalls)},
          {"function_call", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::ToolCalls)},
          {"tool_use", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::ToolCalls)},
          {"content_filter", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::ContentFilter)},
          {"safety", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::ContentFilter)},
          {"blocklist", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::ContentFilter)},
          {"prohibited_content", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::ContentFilter)},
          {"spii", Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::ContentFilter)},
        ]

        # `reason` in the dialect's own vocabulary, then the shared one;
        # anything else is an unknown reason, which fails the turn.
        def self.finish_reason(
          reason : String,
          quirks : Crig::Providers::OpenAI::Wire::Chat::Quirks,
        ) : Crig::Completion::FinishReason
          quirks.finishes[reason]? ||
            CHAT_FINISHES.find { |(name, _finish)| name == reason }.try(&.[1]) ||
            Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Other, reason)
        end

        # A gateway's upstream-native finish reason, lowercased; an unknown one
        # is an unknown reason.
        def self.native_finish_reason(reason : String) : Crig::Completion::FinishReason
          lowered = reason.downcase
          NATIVE_FINISHES.find { |(name, _finish)| name == lowered }.try(&.[1]) ||
            Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Other, lowered)
        end

        # Detect an in-band provider error envelope on a compatible Chat
        # Completions SSE `data:` payload (upstream #2258-B6). A null or empty
        # `error` (which can accompany a valid terminal usage event) and an
        # absent one are not errors; a non-empty `choices` array means a live
        # content chunk that happens to carry an `error`, so the choices guard
        # wins. Only a non-empty string `error` or an object envelope is a
        # provider response, preserving the raw body and its (absent) status.
        # The failure is the unified `ProviderError` upstream reports.
        def self.provider_response_from_compatible_sse_data(data : String) : Crig::ProviderError?
          value = begin
            JSON.parse(data)
          rescue JSON::ParseException
            return
          end
          object = value.as_h?
          return unless object

          error = object["error"]?
          return unless error
          is_object = !error.as_h?.nil?
          is_nonempty_string = error.as_s?.try { |text| !text.empty? } == true
          return unless is_object || is_nonempty_string

          # Only populated choices establish content; an empty or null
          # `choices` must not mask an error.
          if choices = object["choices"]?.try(&.as_a?)
            return unless choices.empty?
          end

          Crig::ProviderError.from_provider_body(data)
        end
      end
    end
  end
end
