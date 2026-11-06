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
        # Divergence (registered in `plans/v43.md`): a streamed request is
        # refused at encode time until `ChatDecoder`'s SSE half is ported, so no
        # request leaves that the decoder cannot fold.
        class Chat
          include Crig::Wire::Wire

          alias Op = Crig::Operation::Completion
          alias Frame = Crig::HttpClient::WireFrame
          alias Payload = Crig::Wire::Encoded

          # The provider this wire speaks to.
          getter provider : CohereConfig
          # The model this wire addresses.
          getter model : String

          def initialize(@provider : CohereConfig, @model : String)
          end

          def describe : Crig::Wire::Descriptor
            Crig::Wire::Descriptor.new(Cohere::ISSUER).model(@model)
          end

          def encode(request : Op::Request, mode : Crig::Wire::Mode) : Payload
            if mode.streaming?
              raise Crig::EncodeError.request(
                "the Cohere chat stream decoder is not ported yet, so a streamed request is refused"
              )
            end

            body = CohereCompletionRequest.from_request(@model, request).to_json_value

            target = URI.parse("#{@provider.base_url}/v2/chat").request_target
            http_request = HTTP::Request.new("POST", target)
            http_request.headers["Content-Type"] = "application/json"
            http_request.headers["Authorization"] = "Bearer #{@provider.api_key.expose}"
            Crig::Wire::Encoded.new(
              http_request,
              Crig::HttpClient::Framing::Whole,
              # Cohere documents no request-id response header: `x-debug-trace-id`
              # is a debug handle, so the normalized id stays unset by design.
              route: "/v2/chat",
              body: Crig::Wire::Body.new(body.to_json.to_slice),
            )
          end

          def decoder : Crig::Wire::Decoder(Op, ChatEvent, Frame, Writer)
            ChatDecoder.new
          end
        end

        # One classified chat frame: a buffered `chat` reply body.
        struct ChatEvent
          getter document : JSON::Any?

          def initialize(@document : JSON::Any? = nil)
          end

          def self.reply(document : JSON::Any) : self
            new(document)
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
          def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(ChatEvent)
            text = frame.as_str
            document = begin
              JSON.parse(text)
            rescue error : JSON::ParseException
              return Crig::Wire::WireEvent(ChatEvent).corrupt(error)
            end
            # A reply is recognized by its assistant message; anything else is
            # preserved rather than guessed at.
            if document["message"]?.try(&.as_h?) && document["id"]?
              return Crig::Wire::WireEvent(ChatEvent).known(ChatEvent.reply(document))
            end

            Crig::Wire::WireEvent(ChatEvent).unknown(
              document["type"]?.try(&.as_s?) || "",
              Crig::Streaming::UnknownPayload.new(document),
            )
          end

          def decode(event : ChatEvent, writer : Writer) : Crig::Wire::Flow
            document = event.document ||
                       raise Crig::ProviderError.response("Cohere reply carried no chat body")
            interpret_reply(document, writer)
            Crig::Wire::Flow::Ended
          end

          # The reply body: its parts, then the end.
          private def interpret_reply(document : JSON::Any, writer : Writer) : Nil
            response = CompletionResponse.from_json_value(document)
            id = response.id
            usage = response.usage.try(&.completion_usage) || Crig::Completion::Usage.new

            writer.message_id(id)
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
