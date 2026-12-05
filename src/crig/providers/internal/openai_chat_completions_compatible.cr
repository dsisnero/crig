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

        struct CompatibleToolCallChunk
          getter index : Int32
          getter id : String?
          getter name : String?
          getter arguments : String?

          def initialize(@index : Int32, @id : String? = nil, @name : String? = nil, @arguments : String? = nil)
          end

          def has_nonempty_name? : Bool
            !!@name.try { |val| !val.empty? }
          end

          def has_nonempty_arguments? : Bool
            !!@arguments.try { |a| !a.empty? }
          end

          def starts_new_tool_call? : Bool
            has_nonempty_name? && (@arguments.nil? || !!@arguments.try(&.empty?))
          end

          # ameba:disable Naming/PredicateName
          def is_complete_single_chunk? : Bool
            has_nonempty_name? && has_nonempty_arguments?
          end
          # ameba:enable Naming/PredicateName
        end

        struct CompatibleChoice
          getter finish_reason : CompatibleFinishReason
          getter text : String?
          getter reasoning : String?
          getter tool_calls : Array(CompatibleToolCallChunk)

          def initialize(
            @finish_reason : CompatibleFinishReason = CompatibleFinishReason::Other,
            @text : String? = nil,
            @reasoning : String? = nil,
            @tool_calls : Array(CompatibleToolCallChunk) = [] of CompatibleToolCallChunk,
          )
          end
        end

        struct CompatibleChunk(U)
          getter response_model : String?
          getter choice : CompatibleChoice?
          getter usage : U?

          def initialize(
            @response_model : String? = nil,
            @choice : CompatibleChoice? = nil,
            @usage : U? = nil,
          )
          end
        end

        def self.should_evict_distinct_named_tool_call(
          existing : Crig::RawStreamingToolCall,
          incoming : CompatibleToolCallChunk,
        ) : Bool
          new_id = incoming.id
          new_name = incoming.name
          return false if new_id.nil? || new_id.empty?
          return false if new_name.nil? || new_name.empty?
          return false if existing.id.empty?
          return false unless existing.id != new_id
          return false if existing.name.empty?

          existing.name != new_name || incoming.starts_new_tool_call?
        end

        def self.append_tool_call_arguments(tool_call : Crig::RawStreamingToolCall, chunk : String) : Crig::RawStreamingToolCall
          current_args = if tool_call.arguments.raw.nil?
                           ""
                         elsif str = tool_call.arguments.as_s?
                           if str.strip == "null" && !chunk.strip.empty?
                             ""
                           else
                             str
                           end
                         else
                           tool_call.arguments.to_json
                         end

          combined = current_args + chunk

          if combined.strip.starts_with?('{') && combined.strip.ends_with?('}')
            tool_call.arguments = JSON.parse(combined)
          else
            tool_call.arguments = JSON::Any.new(combined)
          end

          tool_call
        rescue
          tool_call.arguments = JSON::Any.new(combined)
          tool_call
        end

        def self.finalize_completed_streaming_tool_call(tool_call : Crig::RawStreamingToolCall) : Crig::RawStreamingToolCall
          if tool_call.arguments.raw.nil?
            tool_call.arguments = JSON::Any.new({} of String => JSON::Any)
          end
          tool_call
        end

        def self.finalize_pending_tool_call(tool_call : Crig::RawStreamingToolCall) : Crig::RawStreamingToolCall?
          return if tool_call.name.empty?

          if tool_call.arguments.raw.nil?
            tool_call.arguments = JSON::Any.new({} of String => JSON::Any)
            return tool_call
          end

          if str = tool_call.arguments.as_s?
            if str.strip.empty?
              tool_call.arguments = JSON::Any.new({} of String => JSON::Any)
              return tool_call
            end
            begin
              parsed = Crig::JSONUtils.parse_tool_arguments(str)
            rescue
              return
            end
            tool_call.arguments = parsed
          end

          tool_call
        end

        private def self.drain_finalized_tool_calls(
          tool_calls : Hash(Int32, Crig::RawStreamingToolCall),
        ) : Array(Crig::RawStreamingToolCall)
          completed = [] of Crig::RawStreamingToolCall
          pending = tool_calls.to_a.sort_by!(&.[0])
          tool_calls.clear

          pending.each do |_, tool_call|
            if finalized = finalize_pending_tool_call(tool_call)
              completed << finalized
            end
          end

          completed
        end

        def self.take_finalized_tool_calls(
          tool_calls : Hash(Int32, Crig::RawStreamingToolCall),
        ) : Array(Crig::RawStreamingToolCall)
          drain_finalized_tool_calls(tool_calls)
        end

        # Intermediate items produced by the SSE stream processor.  Callers
        # convert these to their specific RawStreamingChoice(T) variant.
        struct StreamItem
          getter text : String?
          getter reasoning : String?
          getter tool_call_delta_id : String?
          getter tool_call_delta_internal_id : String?
          getter tool_call_delta_content : Crig::ToolCallDeltaContent?
          getter tool_call : Crig::RawStreamingToolCall?

          def initialize(
            @text : String? = nil,
            @reasoning : String? = nil,
            @tool_call_delta_id : String? = nil,
            @tool_call_delta_internal_id : String? = nil,
            @tool_call_delta_content : Crig::ToolCallDeltaContent? = nil,
            @tool_call : Crig::RawStreamingToolCall? = nil,
          )
          end
        end

        # Common SSE stream processor shared by all OpenAI Chat Completions-compatible
        # providers.  Each provider supplies a profile with normalize_chunk and
        # build_final_response callables to handle provider-specific chunk parsing.
        #
        # Returns an array of intermediate StreamItems plus the accumulated usage
        # value.  Callers convert StreamItems to their concrete RawStreamingChoice(T)
        # and append build_final_response(usage) as the final response.
        #
        # This deliberately handles only the SSE framing common to the
        # OpenAI-compatible endpoints. Provider profiles remain responsible for
        # parsing their JSON payloads and deciding malformed-payload policy.
        def self.each_sse_data_line(io : IO, & : String -> Nil) : Nil
          io.each_line do |line|
            next unless line.starts_with?("data:")

            data = line.lchop("data:").strip
            next if data.empty?
            break if data == "[DONE]"

            yield data
          end
        end

        # ameba:disable Metrics/CyclomaticComplexity
        def self.process_compatible_sse_stream(
          text : String,
          profile,
        )
          items = [] of StreamItem
          tool_calls = Hash(Int32, Crig::RawStreamingToolCall).new
          final_usage = nil

          text.each_line do |line|
            stripped = line.strip
            next if stripped.empty?
            next unless stripped.starts_with?("data:")
            data = stripped.lchop("data:").strip
            next if data.empty? || data == "[DONE]"

            # An in-band error envelope ends the stream with the provider's
            # own response instead of being silently skipped (upstream #2258-B6).
            if error = provider_response_from_compatible_sse_data(data)
              raise error
            end

            chunk = begin
              profile.normalize_chunk(data)
            rescue Exception
              break
            end

            next unless chunk

            # A reply id is not a stream item: the fold reads it from the
            # reply's origin, so nothing is emitted for it.
            if usage = chunk.usage
              final_usage = usage
              next unless chunk.choice
            end

            choice = chunk.choice
            next unless choice

            choice.tool_calls.each do |incoming|
              if (existing = tool_calls[incoming.index]?) &&
                 profile.should_evict(existing, incoming)
                if evicted = tool_calls.delete(incoming.index)
                  finalized = OpenAICompatible.finalize_completed_streaming_tool_call(evicted)
                  items << StreamItem.new(tool_call: finalized)
                end
              end

              existing_tc = tool_calls[incoming.index]? || begin
                tc = Crig::RawStreamingToolCall.empty
                tool_calls[incoming.index] = tc
                tc
              end

              if (id = incoming.id) && !id.empty?
                existing_tc.id = id
              end

              if (name = incoming.name) && !name.empty?
                existing_tc.name = name
                items << StreamItem.new(
                  tool_call_delta_id: existing_tc.id,
                  tool_call_delta_internal_id: existing_tc.id.empty? ? incoming.index.to_s : existing_tc.id,
                  tool_call_delta_content: Crig::ToolCallDeltaContent.name(name),
                )
              end

              if (arguments = incoming.arguments) && !arguments.empty?
                existing_tc = OpenAICompatible.append_tool_call_arguments(existing_tc, arguments)
                internal_id = existing_tc.id.empty? ? incoming.index.to_s : existing_tc.id
                items << StreamItem.new(
                  tool_call_delta_id: existing_tc.id,
                  tool_call_delta_internal_id: internal_id,
                  tool_call_delta_content: Crig::ToolCallDeltaContent.delta(arguments),
                )
              end

              tool_calls[incoming.index] = existing_tc

              if profile.should_emit_completed_tool_call_immediately(existing_tc, incoming)
                tool_calls.delete(incoming.index)
                items << StreamItem.new(tool_call: existing_tc)
              end
            end

            if profile.responds_to?(:decorate_tool_call)
              profile.decorate_tool_call(choice.tool_calls, tool_calls)
            end

            if (reasoning = choice.reasoning) && !reasoning.empty?
              items << StreamItem.new(reasoning: reasoning)
            end

            if (text = choice.text) && !text.empty?
              items << StreamItem.new(text: text)
            end

            if choice.finish_reason.tool_calls?
              OpenAICompatible.take_finalized_tool_calls(tool_calls).each do |finalized|
                items << StreamItem.new(tool_call: finalized)
              end
            end
          end

          OpenAICompatible.take_finalized_tool_calls(tool_calls).each do |finalized|
            items << StreamItem.new(tool_call: finalized)
          end

          {items, final_usage}
        end

        # Convert a StreamItem into a RawStreamingChoice(T).  Callers use
        # raw_choices = items.map { |item| OpenAICompatible.convert(item) }
        def self.convert_to_raw_choice(item : StreamItem, return_type : T.class) : Crig::RawStreamingChoice(T) forall T
          if content = item.text
            Crig::RawStreamingChoice(T).message(content)
          elsif content = item.reasoning
            Crig::RawStreamingChoice(T).reasoning_delta(nil, content)
          elsif content = item.tool_call_delta_content
            Crig::RawStreamingChoice(T).tool_call_delta(
              item.tool_call_delta_id || "",
              item.tool_call_delta_internal_id || "",
              content,
            )
          elsif tc = item.tool_call
            Crig::RawStreamingChoice(T).tool_call(tc)
          else
            Crig::RawStreamingChoice(T).message("")
          end
        end
      end
    end
  end
end
