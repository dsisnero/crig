require "json"
require "../../../internal/openai_chat_completions_compatible"
require "./quirks"

module Crig
  module Providers
    module OpenAI
      module Wire
        module Chat
          # What one Chat Completions frame is, by shape alone (upstream's
          # `ChatDecoder::classify`, read without decoding the frame): a streamed
          # chunk, the whole `chat.completion` body, a gateway's bare-string
          # reply, the `[DONE]` sentinel, the wire's in-band error envelope, or
          # valid JSON of no shape this wire knows.
          #
          # The decoder additionally decodes a frame into the typed shape it
          # folds, which is where a recognized frame that does not decode is
          # reported corrupt; a reply's document needs only the shape, because it
          # rebuilds the body from the fields the provider stated.
          module ChatFrameShape
            enum Shape
              Chunk
              Whole
              BareText
              Done
              Failure
              Unrecognized
            end

            # One routed frame: its shape, the payload as stated when it is a
            # chunk or a whole body, and the text of a bare-string reply.
            struct Routed
              getter shape : Shape
              getter value : JSON::Any?
              getter text : String?

              def initialize(@shape : Shape, @value : JSON::Any? = nil, @text : String? = nil)
              end
            end

            # What `data` is, by shape alone, as the decoder reads it for the
            # same dialect.
            def self.route(data : String, quirks : Quirks) : Routed
              # `[DONE]` is the wire's terminal sentinel, not JSON.
              return Routed.new(Shape::Done) if data == "[DONE]"
              # The in-band error envelope arrives with a 200 status and is the
              # wire's own terminal failure, never a frame of the reply.
              if Crig::Providers::Internal::OpenAICompatible
                   .provider_response_from_compatible_sse_data(data)
                return Routed.new(Shape::Failure)
              end
              if quirks.accepts_bare_string_reply? && (text = bare_string(data))
                return Routed.new(Shape::BareText, text: text)
              end

              value =
                begin
                  JSON.parse(data)
                rescue JSON::ParseException
                  return Routed.new(Shape::Unrecognized)
                end
              fields = value.as_h? || return Routed.new(Shape::Unrecognized)
              # A frame is a chat frame when it names a chunk or carries
              # choices, which is how the decoder recognizes one.
              object = fields["object"]?.try(&.as_s?)
              return Routed.new(Shape::Unrecognized) unless object == "chat.completion.chunk" || fields.has_key?("choices")

              Routed.new(whole?(object, fields) ? Shape::Whole : Shape::Chunk, value: value)
            end

            # The `object` tag decides when the dialect sends one: stream chunks
            # may carry whole messages. Several gateways omit it.
            private def self.whole?(object : String?, fields : Hash(String, JSON::Any)) : Bool
              return object == "chat.completion" if object

              choices = fields["choices"]?.try(&.as_a?) || [] of JSON::Any
              choices.any? { |choice| choice.as_h?.try(&.has_key?("message")) || false }
            end

            # The text of a frame that is a bare JSON string, when it is one.
            private def self.bare_string(data : String) : String?
              JSON.parse(data).as_s?
            rescue JSON::ParseException
              nil
            end
          end
        end
      end
    end
  end
end
