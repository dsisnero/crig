require "json"
require "./frame"
require "./event"
require "./quirks"
require "./reasoning_detail"
require "./streaming_completion_response"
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
            @usage : JSON::Any?
            @finish_reason : Crig::Completion::FinishReason?
            @response_id : String?
            @response_model : String?
            @logprobs : JSON::Any?
            @additional_params : JSON::Any?
            @saw_terminal : Bool
            @saw_any_valid_frame : Bool

            def initialize(@provider : String = "openai", @quirks : Quirks = Quirks.openai)
              @text = nil
              @thoughts = Crig::Providers::Internal::Thoughts.new
              @usage = nil
              @finish_reason = nil
              @response_id = nil
              @response_model = nil
              @logprobs = nil
              @additional_params = nil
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

              # Supported bare-string replies must be recognized before object
              # classification: a non-object frame is otherwise unmodeled.
              if @quirks.accepts_bare_string_reply? && (text = bare_string(data))
                return Crig::Wire::WireEvent(ChatEvent).known(ChatEvent.bare_text(text))
              end

              classified = Crig::Providers::Internal::Wire.classify_chat_completions_frame(data) do |json|
                ChatFrame.decode(json)
              end
              classified.map do |typed|
                typed.whole? ? ChatEvent.whole(typed) : ChatEvent.chunk(typed)
              end
            end

            # The text of a frame that is a bare JSON string, when it is one.
            private def bare_string(data : String) : String?
              JSON.parse(data).as_s?
            rescue JSON::ParseException
              nil
            end

            def decode(event : ChatEvent, writer : Writer) : Crig::Wire::Flow
              case event.kind
              in .chunk?
                interpret_chunk(event.chunk.as(ChatFrame), writer)
                Crig::Wire::Flow::More
              in .whole?
                interpret_whole(event.whole.as(ChatFrame), writer)
              in .bare_text?
                interpret_bare_text(event.text || "", writer)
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
              # The chunk's id is the message id the streamed surface exposes;
              # it is not replayed as a message id, only reported.
              if id = frame.id
                writer.message_id(id)
              end
              choice = frame.primary
              return unless choice

              # A candidate other than the primary one is not this reply's
              # token metadata.
              if logprobs = choice.logprobs
                @logprobs = Crig::Completion::AdditionalParams.merge(@logprobs, logprobs)
              end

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

            # The `chat.completion` body: the parts a stream of the same turn
            # would have written, then the end (upstream
            # `ChatDecoder::interpret_whole`). One emitter for both shapes, so
            # a turn normalizes the same way whichever the provider sends.
            # ameba:disable Metrics/CyclomaticComplexity
            private def interpret_whole(frame : ChatFrame, writer : Writer) : Crig::Wire::Flow
              @saw_any_valid_frame = true
              choice = frame.primary || raise Crig::Completion::CompletionError.response_error(
                "Response contained no choices")
              reason = finish_reason(choice)
              message = choice.message
              unless message && message.kind.assistant?
                raise Crig::Completion::CompletionError.response_error(
                  "Response did not contain a valid message or tool call")
              end

              absorb_metadata(frame)
              @logprobs = choice.logprobs
              @finish_reason = reason
              @saw_terminal = true

              # The streamed path concatenates a turn's text fragments into one
              # part, so the unary body's parts join the same way rather than
              # producing a different number of parts for the same turn.
              text = message.assistant_content.map(&.text).join
              # This wire spells a refusal as a *sibling* of `content`
              # (`{"content": null, "refusal": "…"}`), so a path reading
              # `content` alone would drop it entirely.
              if refusal = Crig::Providers::OpenAI::Chat::Message.assistant_refusal_fallback(
                   message.assistant_content, message.refusal)
                text += refusal
              end

              reasoning = message.reasoning_content
              reasoning = nil if reasoning.try(&.empty?)
              details = @quirks.reasoning_details? ? ReasoningDetail.details(message.reasoning_details) : [] of ReasoningDetail
              blocks = details.compact_map(&.whole_reasoning)
              # Prefer replayable structured blocks to avoid duplicating their
              # plaintext display; without them, keep plaintext and any
              # signature-only detail.
              signature = details.compact_map(&.text_signature).first?
              unless blocks.empty?
                reasoning = nil
                signature = nil
              end

              # Truncation or filtering can leave no visible content; retain
              # its reason and usage. Empty replies without such a reason are
              # response errors.
              cut_short = @finish_reason.try(&.truncated_output?) || false
              if text.empty? && message.tool_calls.empty? && reasoning.nil? && blocks.empty? && !cut_short
                raise Crig::Completion::CompletionError.response_error(
                  Crig::Completion::EMPTY_RESPONSE_ERROR)
              end

              # Reasoning details are the turn's own output, so they are
              # written before the text and tool calls, exactly as the
              # streamed path orders them.
              blocks.each { |block| writer.reasoning_block(block) }
              emit_parts(writer, reasoning, signature, text.empty? ? nil : text, !message.tool_calls.empty?)
              close_text(writer)

              # Each call is buffered at its own position, so separate id-less
              # calls stay distinct.
              message.tool_calls.each_with_index do |call, index|
                writer.call_fragment(
                  index,
                  Crig::Operation::CallFragment.new(id: call.id, name: call.function.name),
                )
                writer.announce_pending(index, call.function.arguments)
                writer.close_pending(index, Crig::Operation::IfMalformed::Fail)
              end

              end_reply(writer)
            end

            # A bare string is the whole answer: no metadata and no terminal
            # reason, because that is what the gateway sent (upstream
            # `ChatEvent::BareText`).
            private def interpret_bare_text(text : String, writer : Writer) : Crig::Wire::Flow
              @saw_any_valid_frame = true
              @saw_terminal = true
              unless text.empty?
                slot = writer.open_text
                writer.write_text(slot, text)
                writer.end_text(slot)
              end
              end_reply(writer)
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

              end_reply(writer, streamed: true)
            end

            # Write the provider's end of the reply. A stream's `raw` is the
            # native terminal record the chunks built; a whole body's is the
            # body itself, which the transport keeps (upstream
            # `ChatDecoder::end`).
            private def end_reply(writer : Writer, streamed : Bool = false) : Crig::Wire::Flow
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

              record = take_terminal_record
              writer.raw(record.to_json_any) if streamed
              writer.end(record.into_finish(@quirks.reliable_reasoning_count?))
            end

            # The provider's terminal record, taken out of the decoder the way
            # upstream `ChatDecoder::end` takes it: a second end cannot
            # duplicate a record already written.
            private def take_terminal_record : StreamingCompletionResponse
              record = StreamingCompletionResponse.new(
                usage: @usage,
                finish_reason: @finish_reason,
                response_id: @response_id,
                model: @response_model,
                logprobs: @logprobs,
                additional_params: @additional_params,
              )
              @usage = nil
              @finish_reason = nil
              @response_id = nil
              @response_model = nil
              @logprobs = nil
              @additional_params = nil
              record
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
              if usage = frame.usage_raw
                @usage = usage
              end
              @additional_params = Crig::Completion::AdditionalParams.merge(@additional_params, frame.additional_params)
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
