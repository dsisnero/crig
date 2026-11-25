require "json"
require "../../../wire/decoder"
require "../../../wire/out"
require "../../../wire/flow"
require "../../../operation/completion"
require "../../../operation/finish"
require "../../../operation/turn"
require "../../../operation/seal"
require "../../../streaming/event"
require "../completion"
require "../streaming"

module Crig
  module Providers
    module Anthropic
      module Wire
        # The writer a Messages decoder fills (upstream
        # `Out<'id, Completion>` for the Messages wire).
        alias Writer = Crig::Wire::Out(
          Crig::Operation::Completion,
          Crig::Streaming::StreamEvent,
          Crig::Operation::Finish,
          Crig::Operation::Turn,
        )

        # One classified Messages frame (upstream `streaming::Event`): a whole
        # `type: "message"` reply, or one event of the Messages SSE stream.
        struct MessagesEvent
          # The reply body, for a buffered `message`.
          getter document : JSON::Any?
          # The streamed event, for one `data:` payload of a stream.
          getter event : StreamingEvent?
          # The frame as the provider sent it, for a streamed event: what a
          # reply's document rebuilds from (upstream `MessagesEvent::fields`).
          getter fields : JSON::Any?

          def initialize(
            @document : JSON::Any? = nil,
            @event : StreamingEvent? = nil,
            @fields : JSON::Any? = nil,
          )
          end

          def self.message(document : JSON::Any) : self
            new(document: document)
          end

          def self.stream(event : StreamingEvent, fields : JSON::Any? = nil) : self
            new(event: event, fields: fields)
          end

          # Whether this is the buffered whole-message shape.
          def message? : Bool
            !@document.nil?
          end
        end

        # The Messages reply decoder (upstream `MessagesDecoder`,
        # `providers/anthropic/streaming.rs`): folds a buffered `message` body or
        # a sequence of Messages SSE events into the same reply, so the two
        # shapes of one turn normalize identically.
        class MessagesDecoder < Crig::Wire::Decoder(
          Crig::Operation::Completion,
          MessagesEvent,
          Crig::HttpClient::WireFrame,
          Writer,
        )
          # The provider name a folded reasoning value is sealed to: the
          # dialect's own name.
          getter provider : String

          @text_slots : Hash(Int32, Int32)
          @reasoning_slots : Hash(Int32, Int32)
          @open_calls : Set(Int32)
          @signatures : Hash(Int32, String)
          @start_usage : Crig::Completion::Usage?
          @delta_usage : Crig::Completion::Usage?
          @message_id : String?
          @response_id : String?
          @model : String?
          @finish_reason : Crig::Completion::FinishReason?
          @saw_any_valid_frame : Bool
          @saw_terminal : Bool

          def initialize(@provider : String = Anthropic::ISSUER)
            @text_slots = {} of Int32 => Int32
            @reasoning_slots = {} of Int32 => Int32
            @open_calls = Set(Int32).new
            @signatures = {} of Int32 => String
            @start_usage = nil
            @delta_usage = nil
            @message_id = nil
            @response_id = nil
            @model = nil
            @finish_reason = nil
            @saw_any_valid_frame = false
            @saw_terminal = false
          end

          def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(MessagesEvent)
            text = frame.as_str
            document = begin
              JSON.parse(text)
            rescue error : JSON::ParseException
              return Crig::Wire::WireEvent(MessagesEvent).corrupt(error)
            end
            type = document["type"]?.try(&.as_s?)
            if type == "message"
              return Crig::Wire::WireEvent(MessagesEvent).known(MessagesEvent.message(document))
            end

            event = begin
              StreamingEvent.from_json_value(document)
            rescue error : JSON::ParseException
              return Crig::Wire::WireEvent(MessagesEvent).corrupt(error)
            rescue error : KeyError | TypeCastError
              # A recognized event missing a field its type requires is a
              # corrupt frame, not an unmodeled one.
              return Crig::Wire::WireEvent(MessagesEvent).corrupt(
                JSON::ParseException.new("malformed Anthropic event: #{error.message}", 0, 0)
              )
            end
            if event.kind.unknown?
              return Crig::Wire::WireEvent(MessagesEvent).unknown(
                type || "",
                Crig::Streaming::UnknownPayload.new(document),
              )
            end

            Crig::Wire::WireEvent(MessagesEvent).known(MessagesEvent.stream(event, document))
          end

          def decode(event : MessagesEvent, writer : Writer) : Crig::Wire::Flow
            if document = event.document
              interpret_message(document, writer)
              return Crig::Wire::Flow::Ended
            end

            streamed = event.event ||
                       raise Crig::ProviderError.response("Anthropic reply carried no event")
            interpret_streamed(streamed, writer)
          end

          # A stream that stops without the provider's own end is truncated.
          def eof(writer : Writer) : Crig::Wire::Flow
            raise Crig::ProviderError.truncated unless @saw_terminal

            end_reply(writer)
          end

          # The `message` body: its parts, then the end (upstream
          # `MessagesDecoder::interpret_whole`).
          private def interpret_message(document : JSON::Any, writer : Writer) : Nil
            @saw_any_valid_frame = true
            @saw_terminal = true
            @message_id = document["id"]?.try(&.as_s?)
            @response_id = @message_id
            @model = document["model"]?.try(&.as_s?)
            if usage = document["usage"]?.try { |value| PartialUsage.from_json(value.to_json) }
              @start_usage = usage.token_usage
            end
            @finish_reason = Anthropic.finish_reason_from_stop_reason(
              document["stop_reason"]?.try(&.as_s?),
            )

            if id = @message_id
              writer.message_id(id)
            end
            writer.issued_by(Crig::Completion::Issuer.new(@provider))

            (document["content"]?.try(&.as_a?) || [] of JSON::Any).each_with_index do |block, index|
              write_content(block, index, writer)
            end

            end_reply(writer)
          end

          # One streamed event (upstream `MessagesDecoder::interpret`).
          private def interpret_streamed(event : StreamingEvent, writer : Writer) : Crig::Wire::Flow
            case event.kind
            in .message_start?
              @saw_any_valid_frame = true
              message = event.message ||
                        raise Crig::ProviderError.response("Missing Anthropic message start")
              @message_id = message.id
              @response_id = message.id
              @model = message.model
              @start_usage = message.usage.token_usage
              writer.message_id(message.id)
              writer.issued_by(Crig::Completion::Issuer.new(@provider))
              Crig::Wire::Flow::More
            in .content_block_start?
              @saw_any_valid_frame = true
              start_block(event, writer)
              Crig::Wire::Flow::More
            in .content_block_delta?
              @saw_any_valid_frame = true
              apply_delta(event, writer)
              Crig::Wire::Flow::More
            in .content_block_stop?
              stop_block(event, writer)
              Crig::Wire::Flow::More
            in .message_delta?
              @saw_any_valid_frame = true
              if delta = event.message_delta
                @finish_reason = Anthropic.finish_reason_from_stop_reason(delta.stop_reason)
              end
              @delta_usage = event.usage.try(&.token_usage)
              Crig::Wire::Flow::More
            in .message_stop?
              @saw_terminal = true
              end_reply(writer)
            in .ping?
              Crig::Wire::Flow::More
            in .error?
              raise provider_failure(event)
            in .unknown?
              Crig::Wire::Flow::More
            end
          end

          # A content block opening: a text part, a reasoning part, or a call.
          private def start_block(event : StreamingEvent, writer : Writer) : Nil
            index = event.index || 0
            block = event.content_block ||
                    raise Crig::ProviderError.response("Missing Anthropic content block")
            case block.kind
            in .text?
              @text_slots[index] = writer.open_text
            in .thinking?
              @reasoning_slots[index] = writer.open_reasoning
              if thinking = block.thinking
                unless thinking.empty?
                  writer.write_reasoning(@reasoning_slots[index], thinking)
                end
              end
              if signature = block.signature
                @signatures[index] = signature
              end
            in .tool_use?, .server_tool_use?
              id = block.id || raise Crig::ProviderError.response("Missing Anthropic tool use id")
              name = block.name || raise Crig::ProviderError.response("Missing Anthropic tool use name")
              # A call is buffered under its wire index, as every completion
              # wire buffers one: the provider's id turns it into a call the
              # reply may echo back on replay.
              @open_calls.add(index)
              writer.call_fragment(
                index,
                Crig::Operation::CallFragment.new(id: id, name: name),
              )
              if input = block.input
                # A server tool announces its whole input with the block.
                writer.announce_pending(index, input) unless input.raw.nil?
              end
            in .image?, .tool_result?, .document?, .redacted_thinking?,
               .web_search_tool_result?, .code_execution_tool_result?, .fallback?
              block.raw_provider_content.try do |raw|
                writer.unknown(Crig::Streaming::UnknownPayload.new(raw))
              end
            end
          end

          # A delta inside the open block, routed to the part it belongs to.
          # ameba:disable Metrics/CyclomaticComplexity
          private def apply_delta(event : StreamingEvent, writer : Writer) : Nil
            index = event.index || 0
            delta = event.delta ||
                    raise Crig::ProviderError.response("Missing Anthropic content delta")
            case delta.kind
            in .text_delta?
              if text = delta.text
                if slot = @text_slots[index]?
                  writer.write_text(slot, text) unless text.empty?
                end
              end
            in .input_json_delta?
              if partial = delta.partial_json
                if @open_calls.includes?(index)
                  writer.call_fragment(
                    index,
                    Crig::Operation::CallFragment.new(arguments: partial),
                  ) unless partial.empty?
                end
              end
            in .thinking_delta?
              if thinking = delta.thinking
                if slot = @reasoning_slots[index]?
                  writer.write_reasoning(slot, thinking) unless thinking.empty?
                end
              end
            in .signature_delta?
              if signature = delta.signature
                @signatures[index] = signature
              end
            in .citations_delta?
              if citation = delta.citation
                if slot = @text_slots[index]?
                  writer.text_params(slot, citation_params([citation]))
                end
              end
            in .unknown?
              # A delta this build does not model is not invented.
            end
          end

          # The block closing: its part ends (a reasoning part sealed by the
          # signature the provider sent, when it did).
          private def stop_block(event : StreamingEvent, writer : Writer) : Nil
            index = event.index || 0
            if slot = @text_slots.delete(index)
              writer.end_text(slot)
            end
            if slot = @reasoning_slots.delete(index)
              writer.end_reasoning(slot, Crig::Operation::Seal.new(signature: @signatures.delete(index)))
            end
            if @open_calls.delete(index)
              writer.close_pending(index)
            end
          end

          # The provider's own end of the reply.
          private def end_reply(writer : Writer) : Crig::Wire::Flow
            # A reply that carried no recognizable content cannot establish
            # success.
            raise Crig::ProviderError.truncated unless @saw_any_valid_frame

            writer.end(
              Crig::Operation::Finish.new(
                usage: merged_usage,
                reason: @finish_reason,
                message_id: @message_id,
                response_id: @response_id,
                model: @model,
              ),
            )
          end

          # The counters the stream stated across its events: the opening
          # carries the prompt side, the closing the completion side.
          private def merged_usage : Crig::Completion::Usage
            start = @start_usage
            final = @delta_usage
            Crig::Completion::Usage.new(
              input_tokens: final.try(&.input_tokens) || start.try(&.input_tokens),
              output_tokens: final.try(&.output_tokens) || start.try(&.output_tokens),
              total_tokens: final.try(&.total_tokens) || start.try(&.total_tokens),
              cached_input_tokens: final.try(&.cached_input_tokens) || start.try(&.cached_input_tokens),
              cache_creation_input_tokens: final.try(&.cache_creation_input_tokens) || start.try(&.cache_creation_input_tokens),
            )
          end

          # The in-band error envelope a stream can carry instead of an end.
          private def provider_failure(event : StreamingEvent) : Crig::ProviderError
            payload = event.error
            message = payload.try { |value| value["message"]?.try(&.as_s?) }
            Crig::ProviderError.response(message || "Anthropic stream failed")
          end

          # One assistant content block: text (with its citations), thinking
          # (sealed by its signature), or a tool call the provider issued.
          private def write_content(block : JSON::Any, index : Int32, writer : Writer) : Nil
            content = Content.from_json_value(block)
            case content.kind
            in .text?
              slot = writer.open_text
              text = content.text || ""
              writer.write_text(slot, text) unless text.empty?
              if citations = content.citations
                writer.text_params(slot, citation_params(citations)) unless citations.empty?
              end
              writer.end_text(slot)
            in .thinking?
              slot = writer.open_reasoning
              thinking = content.thinking || ""
              writer.write_reasoning(slot, thinking) unless thinking.empty?
              writer.end_reasoning(slot, Crig::Operation::Seal.new(signature: content.signature))
            in .tool_use?, .server_tool_use?
              write_call(writer, index, content.id, content.name, content.input)
            in .image?, .tool_result?, .document?, .redacted_thinking?, .web_search_tool_result?,
               .code_execution_tool_result?, .fallback?
              # A reply the wire does not model is preserved, not invented.
              writer.unknown(Crig::Streaming::UnknownPayload.new(block))
            end
          end

          private def write_call(
            writer : Writer,
            index : Int32,
            id : String?,
            name : String?,
            input : JSON::Any?,
          ) : Nil
            call_id = id || raise Crig::ProviderError.response("Missing Anthropic tool use id")
            call_name = name || raise Crig::ProviderError.response("Missing Anthropic tool use name")
            writer.call_fragment(
              index,
              Crig::Operation::CallFragment.new(id: call_id, name: call_name),
            )
            writer.announce_pending(index, input || JSON::Any.new(nil))
            writer.close_pending(index)
          end

          # A text part's citations, as the reply's additional params.
          private def citation_params(citations : Array(Citation)) : JSON::Any
            Crig::Providers::OpenAI.build_json_any do |json|
              json.object do
                json.field "citations" do
                  json.array { citations.each(&.raw.to_json(json)) }
                end
              end
            end
          end
        end
      end
    end
  end
end
