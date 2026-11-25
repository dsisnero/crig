require "http/client"
require "json"
require "uri"
require "../../../wire/wire"
require "../../../wire/encoded"
require "../../../wire/descriptor"
require "../../../wire/mode"
require "../../../wire/decoder"
require "../../../wire/flow"
require "../../../wire/out"
require "../../../operation/completion"
require "../../../operation/finish"
require "../../../operation/turn"
require "../config"
require "../completion"
require "../streaming"
require "./chat_document"
require "./routed_document"
require "../../openai/wire/chat/document"
require "../../internal/log_target"

module Crig
  module Providers
    module Cohere
      module Wire
        # The writer a chat decoder fills (upstream `Out<'id, Completion>` for
        # the Cohere chat wire).
        alias Writer = Crig::Wire::Out(
          Crig::Operation::Completion,
          Crig::Streaming::StreamEvent,
          Crig::Operation::Finish,
          Crig::Operation::Turn,
        )

        # The chat wire (upstream `providers/cohere/wire.rs::Chat`, #2538,
        # #2548): `POST /v2/chat` with the provider's bearer credential and one
        # body built through the ported request types, so the wire and the
        # legacy client emit the same request for the same turn.
        #
        # A streamed request adds `"stream": true` to the same body and is
        # framed as SSE; the decoder folds both shapes into the same turn.
        class Chat
          include Crig::Wire::Wire
          include Crig::Completion::Options::Mapper

          # Every option is refused until this wire's provider phase maps it
          # (Guarantee 1: no wire drops an option silently).
          def map_options(
            request : Crig::Completion::Request::CompletionRequest,
            fields : Crig::Completion::Options::OptionFields,
          ) : Crig::Completion::Options::OptionMap
            refuse_unmapped_options(fields, describe.name)
          end

          alias Op = Crig::Operation::Completion
          alias Frame = Crig::HttpClient::WireFrame

          include Crig::Wire::Document::Reassembling(Frame)

          # The document this wire's frames rebuild (upstream
          # `Wire::Reassembler`): each frame goes to the reassembler of the API
          # whose shape it has — this wire's native `/v2/chat` reply, or the
          # Compatibility API's `chat.completion` — and the reply's document is the
          # native one once a native frame arrived.
          def reassembler : Crig::Wire::Document::Reassemble(Frame)
            RoutedDocument.new(
              ChatDocument.new,
              Crig::Providers::OpenAI::Wire::Chat::ChatDocument.new(
                Crig::Providers::OpenAI::Wire::Chat::Quirks.openai,
              ),
            )
          end

          alias Payload = Crig::Wire::Encoded

          # The provider this wire speaks to.
          getter provider : CohereConfig
          # The model this wire addresses.
          getter model : String

          def initialize(@provider : CohereConfig, @model : String)
          end

          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new(Cohere::ISSUER)
              .model(@model)
              # The typed-options route this wire reads beside the shared section:
              # this wire speaks the native chat API (`/v2/chat`), which is the
              # only route the port has until the Compatibility half lands with
              # Cohere's provider phase. The extension's native section is keyed
              # by the same name; the two are asserted together in
              # `spec/crig/providers/cohere/extension_spec.cr`.
              .api("cohere.chat")
          end

          def encode(request : Op::Request, mode : Crig::Wire::Mode) : Payload
            body = CohereCompletionRequest.from_request(@model, request).to_json_value
            body = stream_body(body) if mode.streaming?
            Crig::Providers::Internal.trace_json(
              Crig::Providers::Internal::LogTarget::Completions,
              "Cohere completion request",
              body,
            )

            target = URI.parse("#{@provider.base_url}/v2/chat").request_target
            http_request = HTTP::Request.new("POST", target)
            http_request.headers["Content-Type"] = "application/json"
            http_request.headers["Authorization"] = "Bearer #{@provider.api_key.expose}"
            Crig::Wire::Encoded.new(
              http_request,
              mode.streaming? ? Crig::HttpClient::Framing::Sse : Crig::HttpClient::Framing::Whole,
              # Cohere documents no request-id response header: `x-debug-trace-id`
              # is a debug handle, so the normalized id stays unset by design.
              route: "/v2/chat",
              body: Crig::Wire::Body.new(body.to_json.to_slice),
            )
          end

          def decoder : Crig::Wire::Decoder(Op, ChatEvent, Frame, Writer)
            ChatDecoder.new
          end

          # What a streamed request adds to the same body (upstream merges it
          # into `additional_params`): `"stream": true`.
          private def stream_body(body : JSON::Any) : JSON::Any
            object = body.as_h.dup
            object["stream"] = JSON::Any.new(true)
            JSON::Any.new(object)
          end
        end

        # One classified chat frame: a buffered reply body, one `data:` payload
        # of the chat stream, or the stream's `[DONE]` sentinel.
        struct ChatEvent
          enum Kind
            # A buffered `POST /v2/chat` reply body.
            Reply
            # One streamed event payload.
            Streamed
            # The stream's terminal sentinel.
            Done
          end

          getter kind : Kind
          getter document : JSON::Any?

          def initialize(@kind : Kind, @document : JSON::Any? = nil)
          end

          def self.reply(document : JSON::Any) : self
            new(Kind::Reply, document)
          end

          def self.streamed(document : JSON::Any) : self
            new(Kind::Streamed, document)
          end

          def self.done : self
            new(Kind::Done)
          end
        end

        # The chat reply decoder (upstream `providers/cohere/streaming.rs`'s
        # `ChatDecoder`): folds one buffered reply into the turn. The SSE half is
        # registered in `plans/v43.md`.
        class ChatDecoder < Crig::Wire::Decoder(
          Crig::Operation::Completion,
          ChatEvent,
          Crig::HttpClient::WireFrame,
          Writer,
        )
          @text_slot : Int32?
          @open_call : Int32?
          @next_call : Int32
          @message_id : String?
          @finish_reason : Crig::Completion::FinishReason?
          @usage : Crig::Completion::Usage?
          @saw_any_valid_frame : Bool
          @saw_terminal : Bool

          def initialize
            @text_slot = nil
            @open_call = nil
            @next_call = 0
            @message_id = nil
            @finish_reason = nil
            @usage = nil
            @saw_any_valid_frame = false
            @saw_terminal = false
          end

          def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(ChatEvent)
            text = frame.as_str
            return Crig::Wire::WireEvent(ChatEvent).known(ChatEvent.done) if text == "[DONE]"

            document = begin
              JSON.parse(text)
            rescue error : JSON::ParseException
              return Crig::Wire::WireEvent(ChatEvent).corrupt(error)
            end

            type = document["type"]?.try(&.as_s?)
            if type && Crig::Providers::Cohere::Streaming::StreamingEvent::KNOWN_EVENT_TYPES.includes?(type)
              # A known event whose payload does not fit its schema is a corrupt
              # frame, not an unmodeled one.
              begin
                Crig::Providers::Cohere::Streaming::StreamingEvent.from_json_value(document)
              rescue error : KeyError | TypeCastError | JSON::SerializableError
                return Crig::Wire::WireEvent(ChatEvent).corrupt(
                  JSON::ParseException.new("malformed Cohere event: #{error.message}", 0, 0)
                )
              end
              return Crig::Wire::WireEvent(ChatEvent).known(ChatEvent.streamed(document))
            end

            # A buffered reply is recognized by its assistant message; anything
            # else is preserved rather than guessed at.
            if document["message"]?.try(&.as_h?) && document["id"]?
              return Crig::Wire::WireEvent(ChatEvent).known(ChatEvent.reply(document))
            end

            Crig::Wire::WireEvent(ChatEvent).unknown(
              type || "",
              Crig::Streaming::UnknownPayload.new(document),
            )
          end

          def decode(event : ChatEvent, writer : Writer) : Crig::Wire::Flow
            document = event.document
            case event.kind
            in .reply?
              reply = document ||
                      raise Crig::ProviderError.response("Cohere reply carried no chat body")
              interpret_reply(reply, writer)
              Crig::Wire::Flow::Ended
            in .streamed?
              streamed = document ||
                         raise Crig::ProviderError.response("Cohere event carried no payload")
              interpret_streamed(streamed, writer)
            in .done?
              # The sentinel follows the provider's own end; a stream that
              # reaches it without one is truncated by `eof`.
              Crig::Wire::Flow::More
            end
          end

          # A stream that stops without `message-end` is truncated.
          def eof(writer : Writer) : Crig::Wire::Flow
            raise Crig::ProviderError.truncated unless @saw_terminal

            end_reply(writer)
          end

          # One streamed event (upstream `ChatDecoder::interpret`).
          private def interpret_streamed(document : JSON::Any, writer : Writer) : Crig::Wire::Flow
            case document["type"].as_s
            when "message-start"   then on_message_start(document, writer)
            when "content-start"   then on_content_start(writer)
            when "content-delta"   then on_content_delta(document, writer)
            when "content-end"     then on_content_end(writer)
            when "tool-call-start" then on_tool_call_start(document, writer)
            when "tool-call-delta" then on_tool_call_delta(document, writer)
            when "tool-call-end"   then on_tool_call_end(writer)
            when "message-end"     then on_message_end(document, writer)
            else
              # `tool-plan`/`tool-plan-delta` are display metadata this wire does
              # not model; anything else is left alone rather than guessed at.
              Crig::Wire::Flow::More
            end
          end

          private def on_message_start(document : JSON::Any, writer : Writer) : Crig::Wire::Flow
            @saw_any_valid_frame = true
            @message_id = document["id"]?.try(&.as_s?)
            if id = @message_id
              writer.message_id(id)
            end
            writer.issued_by(Crig::Completion::Issuer.new(Cohere::ISSUER))
            Crig::Wire::Flow::More
          end

          private def on_content_start(writer : Writer) : Crig::Wire::Flow
            @saw_any_valid_frame = true
            @text_slot ||= writer.open_text
            Crig::Wire::Flow::More
          end

          private def on_content_delta(document : JSON::Any, writer : Writer) : Crig::Wire::Flow
            @saw_any_valid_frame = true
            text = document.dig?("delta", "message", "content", "text").try(&.as_s?)
            if text
              if slot = @text_slot
                writer.write_text(slot, text) unless text.empty?
              end
            end
            Crig::Wire::Flow::More
          end

          private def on_content_end(writer : Writer) : Crig::Wire::Flow
            close_text(writer)
            Crig::Wire::Flow::More
          end

          private def on_tool_call_start(document : JSON::Any, writer : Writer) : Crig::Wire::Flow
            @saw_any_valid_frame = true
            start_call(document, writer)
            Crig::Wire::Flow::More
          end

          private def on_tool_call_delta(document : JSON::Any, writer : Writer) : Crig::Wire::Flow
            arguments = document.dig?("delta", "message", "tool_calls", "function", "arguments").try(&.as_s?)
            if arguments
              if index = @open_call
                writer.call_fragment(
                  index,
                  Crig::Operation::CallFragment.new(arguments: arguments),
                ) unless arguments.empty?
              end
            end
            Crig::Wire::Flow::More
          end

          private def on_tool_call_end(writer : Writer) : Crig::Wire::Flow
            # This endpoint drops a call whose assembled arguments never parse
            # (upstream `close_pending(index, IfMalformed::Drop)`).
            if index = @open_call
              @open_call = nil
              writer.close_pending(index, Crig::Operation::IfMalformed::Drop)
            end
            Crig::Wire::Flow::More
          end

          private def on_message_end(document : JSON::Any, writer : Writer) : Crig::Wire::Flow
            @saw_any_valid_frame = true
            if reason = document.dig?("delta", "finish_reason").try(&.as_s?)
              @finish_reason = normalized_finish_reason(FinishReason.from_wire(reason))
            end
            if usage = document.dig?("delta", "usage")
              @usage = Usage.from_json(usage.to_json).completion_usage
            end
            @saw_terminal = true
            end_reply(writer)
          end

          # A text part ends before anything else opens (a call, or the reply).
          private def close_text(writer : Writer) : Nil
            if slot = @text_slot
              @text_slot = nil
              writer.end_text(slot)
            end
          end

          # A tool call opening: its id and name arrive with the first fragment,
          # its arguments stream under it (upstream `tool-call-start`).
          private def start_call(document : JSON::Any, writer : Writer) : Nil
            # A start frame that does not state the call's id, its function, the
            # function's name, and its arguments opens no call, and the
            # fragments after it have nothing to extend (upstream's four `let
            # Some(...) else` guards).
            tool_call = document.dig?("delta", "message", "tool_calls") || return
            id = tool_call["id"]?.try(&.as_s?) || return
            function = tool_call["function"]? || return
            name = function["name"]?.try(&.as_s?) || return
            arguments = function["arguments"]?.try(&.as_s?) || return

            close_text(writer)
            index = @next_call
            @next_call += 1
            @open_call = index
            writer.call_fragment(
              index,
              Crig::Operation::CallFragment.new(id: id, name: name),
            )
            unless arguments.empty?
              writer.call_fragment(
                index,
                Crig::Operation::CallFragment.new(arguments: arguments),
              )
            end
          end

          # The provider's own end of the reply.
          private def end_reply(writer : Writer) : Crig::Wire::Flow
            close_text(writer)
            raise Crig::ProviderError.truncated unless @saw_any_valid_frame

            writer.end(
              Crig::Operation::Finish.new(
                usage: @usage || Crig::Completion::Usage.new,
                reason: @finish_reason,
                message_id: @message_id,
                response_id: @message_id,
              ),
            )
          end

          # The reply body: its parts, then the end.
          private def interpret_reply(document : JSON::Any, writer : Writer) : Nil
            response = CompletionResponse.from_json_value(document)
            # Upstream filters an empty reply id (`Some(reply.id).filter(|id|
            # !id.is_empty())`): the turn reports no id rather than an empty one.
            id = response.id.presence
            usage = response.usage.try(&.completion_usage) || Crig::Completion::Usage.new

            if recorded = id
              writer.message_id(recorded)
            end
            writer.issued_by(Crig::Completion::Issuer.new(Cohere::ISSUER))

            content, citations, tool_calls = response.message

            content.each do |item|
              case item.kind
              in .text?
                slot = writer.open_text
                text = item.text || ""
                writer.write_text(slot, text) unless text.empty?
                unless citations.empty?
                  writer.text_params(slot, citation_params(citations))
                end
                writer.end_text(slot)
              in .thinking?
                slot = writer.open_reasoning
                thinking = item.thinking || ""
                writer.write_reasoning(slot, thinking) unless thinking.empty?
                writer.end_reasoning(slot, Crig::Operation::Seal.new)
              end
            end

            tool_calls.each_with_index do |call, index|
              function = call.function ||
                         raise Crig::ProviderError.response("Cohere tool call carried no function")
              writer.call_fragment(
                index,
                Crig::Operation::CallFragment.new(id: call.id, name: function.name),
              )
              writer.announce_pending(index, function.arguments)
              writer.close_pending(index)
            end

            writer.end(
              Crig::Operation::Finish.new(
                usage: usage,
                reason: normalized_finish_reason(response.finish_reason),
                message_id: id,
                response_id: id,
              ),
            )
          end

          # Cohere's finish reasons, normalized the way the legacy client does.
          private def normalized_finish_reason(reason : FinishReason) : Crig::Completion::FinishReason
            kind = case reason.kind
                   when .complete?, .stop_sequence? then Crig::Completion::FinishReason::Kind::Stop
                   when .max_tokens?                then Crig::Completion::FinishReason::Kind::Length
                   when .tool_call?                 then Crig::Completion::FinishReason::Kind::ToolCalls
                   else                                  Crig::Completion::FinishReason::Kind::Other
                   end
            other = kind.other? ? reason.value : nil
            Crig::Completion::FinishReason.new(kind, other)
          end

          # A reply's citations, as the text part's additional params.
          private def citation_params(citations : Array(Citation)) : JSON::Any
            Crig::Providers::OpenAI.build_json_any do |json|
              json.object do
                json.field "citations" do
                  json.array { citations.each(&.to_json(json)) }
                end
              end
            end
          end
        end
      end
    end
  end
end
