require "json"
require "./frame"
require "./event"
require "./quirks"
require "./reasoning_detail"
require "../../wire"
require "../../../internal/thoughts"
require "../../../internal/wire"
require "../../../internal/openai_chat_completions_compatible"
require "../../../../wire/decoder"
require "../../../../wire/out"
require "../../../../wire/flow"
require "../../../../operation/completion"
require "../../../../operation/call_fragment"
require "../../../../operation/if_malformed"

module Crig
  module Providers
    module OpenAI
      module Wire
        module Chat
          # The writer a chat decoder fills (upstream
          # `Out<'id, Completion>` for the chat wire).
          alias Writer = Crig::Wire::Out(
            Crig::Operation::Completion,
            Crig::Streaming::StreamEvent,
            Crig::Operation::Finish,
            Crig::Operation::Turn,
          )

          # The Chat Completions stream decoder (upstream
          # `providers::openai::wire::chat::ChatDecoder`, #2538, #2617): one
          # state machine that turns chunks into a reply's parts — reasoning,
          # text, then buffered tool calls — and ends it with the provider's
          # finish reason, usage, and ids.
          #
          # The unary `chat.completion` body keeps the existing unary decode
          # path for now, so a frame carrying one classifies as unmodeled.
          class StreamDecoder < Crig::Wire::Decoder(
            Crig::Operation::Completion,
            ChatEvent,
            Crig::HttpClient::WireFrame,
            Writer,
          )
            getter quirks : Quirks

            @provider : String
            @text : Int32?
            @thoughts : Crig::Providers::Internal::Thoughts
            @usage : Crig::Providers::OpenAI::OpenAIUsage?
            @finish_reason : Crig::Completion::FinishReason?
            @response_id : String?
            @response_model : String?
            @saw_terminal : Bool
            @saw_any_valid_frame : Bool

            def initialize(@provider : String = "openai", @quirks : Quirks = Quirks.openai)
              @text = nil
              @thoughts = Crig::Providers::Internal::Thoughts.new
              @usage = nil
              @finish_reason = nil
              @response_id = nil
              @response_model = nil
              @saw_terminal = false
              @saw_any_valid_frame = false
            end

            def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(ChatEvent)
              data = frame.as_str
              # `[DONE]` is the wire's terminal sentinel, not JSON.
              if data == "[DONE]"
                return Crig::Wire::WireEvent(ChatEvent).known(ChatEvent.done)
              end
              # The wire's in-band error envelope arrives with a 200 status and
              # is this wire's own terminal failure.
              if error = Crig::Providers::Internal::OpenAICompatible.provider_response_from_compatible_sse_data(data)
                return Crig::Wire::WireEvent(ChatEvent).known(ChatEvent.failure(error))
              end

              classified = Crig::Providers::Internal::Wire.classify_chat_completions_frame(data) do |json|
                ChatFrame.decode(json)
              end
              if classified.kind.known? && classified.known.as(ChatFrame).whole?
                return Crig::Wire::WireEvent(ChatEvent).unknown(
                  "chat.completion",
                  Crig::Streaming::UnknownPayload.new(JSON.parse(data)),
                )
              end

              classified.map { |chunk| ChatEvent.chunk(chunk) }
            end

            def decode(event : ChatEvent, writer : Writer) : Crig::Wire::Flow
              case event.kind
              in .chunk?
                interpret_chunk(event.chunk.as(ChatFrame), writer)
                Crig::Wire::Flow::More
              in .done?
                # `[DONE]` without a finish reason still ends the turn.
                @saw_terminal = true
                finish(writer)
              in .failure?
                raise event.failure.as(Crig::Completion::CompletionError)
              end
            end

            # A stream that stops after a finish reason without `[DONE]` still
            # ended: some dialects never send the sentinel. A stream that
            # stops without a terminal signal is truncated.
            def eof(writer : Writer) : Crig::Wire::Flow
              raise Crig::Wire::TruncatedError.new unless @saw_terminal

              finish(writer)
            end

            # One `chat.completion.chunk`: metadata, its reasoning, its text,
            # then its tool calls, in the order the wire implies.
            private def interpret_chunk(
              frame : ChatFrame,
              writer : Writer,
            ) : Nil
              @saw_any_valid_frame = true
              absorb_metadata(frame)
              choice = frame.choices.find { |entry| entry.index.nil? || entry.index == 0 }
              return unless choice

              reason = finish_reason(choice)
              if reason
                @finish_reason = reason
                @saw_terminal = true
              end

              delta = choice.delta
              calls = delta.tool_calls
              details = @quirks.reasoning_details? ? ReasoningDetail.details(delta.reasoning_details) : [] of ReasoningDetail

              # Replayable reasoning must precede the tool calls it
              # accompanies.
              details.each do |detail|
                if reasoning = detail.whole_reasoning
                  close_text(writer)
                  writer.reasoning_block(reasoning)
                end
              end
              signature = details.compact_map(&.text_signature).first?
              emit_parts(writer, delta.reasoning_content, signature, delta.visible_text, !calls.empty?)

              calls.each do |incoming|
                close_text(writer)
                if existing = writer.pending_id(incoming.index)
                  if incoming.evicts?(existing, writer.pending_name(incoming.index))
                    # The wire reused this call's index: the call it held is
                    # delivered even when its arguments never parse.
                    writer.close_pending(incoming.index, Crig::Operation::IfMalformed::EmptyObject)
                  end
                end
                writer.call_fragment(
                  incoming.index,
                  Crig::Operation::CallFragment.new(
                    id: incoming.id,
                    name: incoming.function.name,
                    arguments: incoming.function.arguments,
                  ),
                )
                if @quirks.emits_complete_single_chunk_tool_calls? && complete_single_chunk?(incoming)
                  # A probe: the call closes if its input parses, and stays
                  # open for more fragments otherwise.
                  writer.close_pending(incoming.index, Crig::Operation::IfMalformed::KeepOpen)
                end
              end

              if reason.try(&.kind.tool_calls?)
                writer.pending_calls.each do |index|
                  # Completed calls with malformed arguments must fail, not
                  # disappear. Empty arguments remain valid for zero-argument
                  # tools.
                  writer.close_pending(index, Crig::Operation::IfMalformed::Fail)
                end
              end
            end

            # The stream ended: flush the calls the provider delivered, then
            # end the reply. Tool calls the provider fully delivered are
            # content, so a length cut still flushes them.
            private def finish(writer : Writer) : Crig::Wire::Flow
              truncation = @finish_reason.try(&.kind.length?) || false
              writer.pending_calls.each do |index|
                if truncation && !writer.pending_has_arguments(index)
                  writer.drop_pending(index)
                  next
                end
                writer.close_pending(
                  index,
                  truncation ? Crig::Operation::IfMalformed::Drop : Crig::Operation::IfMalformed::Fail,
                )
              end
              # A bare terminator without valid content cannot establish
              # success.
              unless @saw_any_valid_frame
                raise Crig::Wire::TruncatedError.new
              end

              end_reply(writer)
            end

            private def end_reply(writer : Writer) : Crig::Wire::Flow
              close_text(writer)
              @thoughts.close(writer, nil)
              # A gateway's reasoning belongs to the upstream model that
              # produced it.
              if @quirks.upstream_reasoning_issuer? && (model = @response_model)
                writer.issued_by(
                  Crig::Completion::Issuer.new(
                    Crig::Providers::OpenAI::Wire.upstream_reasoning_issuer(@provider, model),
                  ),
                )
              end

              writer.end(
                Crig::Operation::Finish.new(
                  usage: @usage.try(&.to_crig_usage) || Crig::Completion::Usage.new,
                  reason: @finish_reason,
                  response_id: @response_id,
                  model: @response_model,
                ),
              )
            end

            # Reasoning, then text. Reason fragments extend one part; output
            # interleaving it stops its fragments (a later signature still
            # closes it).
            private def emit_parts(
              writer : Writer,
              reasoning : String?,
              signature : String?,
              text : String?,
              calls : Bool,
            ) : Nil
              if reasoning && !reasoning.empty?
                close_text(writer)
                @thoughts.fragment(writer, reasoning)
              end
              if signature
                @thoughts.signature(writer, signature)
              end
              text = nil if text.nil? || text.empty?
              if text || calls
                # These wires omit the boundary before interleaving output.
                @thoughts.boundary
              end
              if text
                @text ||= writer.open_text
                if slot = @text
                  writer.write_text(slot, text)
                end
              end
            end

            private def close_text(writer : Writer) : Nil
              if slot = @text
                @text = nil
                writer.end_text(slot)
              end
            end

            private def absorb_metadata(frame : ChatFrame) : Nil
              if id = frame.id
                @response_id = id
              end
              if model = frame.model
                @response_model = model
              end
              if usage = frame.usage
                @usage = usage
              end
            end

            # The normalized finish reason a choice reported, `nil` when the
            # chunk carried none. A gateway's upstream-native reason is
            # consulted only when the normalized field is absent or empty.
            private def finish_reason(choice : ChatChoice) : Crig::Completion::FinishReason?
              if reason = choice.finish_reason
                return Crig::Completion::FinishReason.from_wire(reason)
              end
              if @quirks.native_finish_reason? && (native = choice.native_finish_reason)
                native_finish_reason(native)
              end
            end

            # A gateway's upstream-native reason, normalized case-insensitively
            # (upstream `map_native_finish_reason`). Unknown values survive
            # lowercased.
            private def native_finish_reason(reason : String) : Crig::Completion::FinishReason
              case reason.downcase
              when "stop", "end_turn", "stop_sequence", "complete", "completed"
                Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop)
              when "length", "max_tokens", "max_output_tokens", "model_length"
                Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Length)
              when "tool_calls", "function_call", "tool_use"
                Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::ToolCalls)
              when "content_filter", "safety", "blocklist", "prohibited_content", "spii"
                Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::ContentFilter)
              else
                Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Other, reason.downcase)
              end
            end

            # A chunk whose call already names its tool and carries
            # non-empty arguments states the whole call.
            private def complete_single_chunk?(
              call : Crig::Providers::OpenAI::Chat::Streaming::ToolCall,
            ) : Bool
              call.has_nonempty_name? && !!call.function.arguments.try { |arguments| !arguments.empty? }
            end
          end
        end
      end
    end
  end
end
