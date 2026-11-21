require "../../../../http_client"
require "../../../../wire/decoder"
require "../../../../wire/flow"
require "../../../../wire/out"
require "../../../../operation/completion"
require "../chat/stream_decoder"
require "../../responses_api/decoder"
require "./open_ai_event"

module Crig
  module Providers
    module OpenAI
      module Wire
        # The writer a route's decoder fills (upstream `Out<'id, Completion>`).
        # Both completion routes decode into the same writer, because the
        # writer is the operation's, not the wire's.
        alias Writer = Crig::Wire::Out(
          Crig::Operation::Completion,
          Crig::Streaming::StreamEvent,
          Crig::Operation::Finish,
          Crig::Operation::Turn,
        )

        # The chosen route's decoder (upstream
        # `wire::route::OpenAiDecoder`): a chat-completions state machine or a
        # Responses one, behind the union event both classify into.
        #
        # This is the adapter the port needs and upstream does not. Upstream's
        # `OpenAiEvent` is the decoder's event and `Out` is the operation's
        # writer, so narrowing a union event to a sub-decoder is a two-line
        # match. The port's `Decoder` declares `decode(event, writer)`, so the
        # union event has to be narrowed *before* the call: this decoder keeps
        # one sub-decoder (the route's own) and answers the other route's
        # events with `More`, exactly as upstream does — the driver feeds each
        # decoder only events from its own classifier.
        class OpenAiDecoder < Crig::Wire::Decoder(
          Crig::Operation::Completion,
          OpenAiEvent,
          Crig::HttpClient::WireFrame,
          Writer,
        )
          @chat : Crig::Wire::Decoder(Crig::Operation::Completion, Chat::ChatEvent, Crig::HttpClient::WireFrame, Writer)?
          @responses : Crig::Wire::Decoder(Crig::Operation::Completion, ResponsesEvent, Crig::HttpClient::WireFrame, Writer)?

          private def initialize(
            @chat : Crig::Wire::Decoder(Crig::Operation::Completion, Chat::ChatEvent, Crig::HttpClient::WireFrame, Writer)?,
            @responses : Crig::Wire::Decoder(Crig::Operation::Completion, ResponsesEvent, Crig::HttpClient::WireFrame, Writer)?,
          )
          end

          # The decoder for a chat-completions reply.
          def self.chat(decoder : Crig::Wire::Decoder(Crig::Operation::Completion, Chat::ChatEvent, Crig::HttpClient::WireFrame, Writer)) : self
            new(decoder, nil)
          end

          # The decoder for a Responses reply.
          def self.responses(decoder : Crig::Wire::Decoder(Crig::Operation::Completion, ResponsesEvent, Crig::HttpClient::WireFrame, Writer)) : self
            new(nil, decoder)
          end

          def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(OpenAiEvent)
            if decoder = @chat
              decoder.classify(frame).map { |event| OpenAiEvent.chat(event) }
            elsif decoder = @responses
              decoder.classify(frame).map { |event| OpenAiEvent.responses(event) }
            else
              raise "an OpenAI decoder has no route"
            end
          end

          def decode(event : OpenAiEvent, writer : Writer) : Crig::Wire::Flow
            case event.kind
            in .chat?
              if decoder = @chat
                decoder.decode(event.chat_event.as(Chat::ChatEvent), writer)
              else
                # The driver feeds each decoder only events from its own
                # classifier; a cross-route event is not this route's to write.
                Crig::Wire::Flow::More
              end
            in .responses?
              if decoder = @responses
                decoder.decode(event.responses_event.as(ResponsesEvent), writer)
              else
                Crig::Wire::Flow::More
              end
            end
          end

          def eof(writer : Writer) : Crig::Wire::Flow
            if decoder = @chat
              decoder.eof(writer)
            elsif decoder = @responses
              decoder.eof(writer)
            else
              raise "an OpenAI decoder has no route"
            end
          end
        end
      end
    end
  end
end
