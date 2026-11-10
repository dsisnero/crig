require "base64"
require "../../../operation/audio_generation"
require "../../internal/wire"
require "./speech_body"
require "./speech_reply"

module Crig
  module Providers
    module OpenAI
      module Wire
        # Decodes a whole speech reply (upstream `SpeechDecoder`). Carries the
        # dialect's [`SpeechBody`] because the body names the reply shape:
        # OpenAI and xAI answer with the audio itself, Hyperbolic with a
        # base64 JSON envelope.
        class SpeechDecoder < Crig::Wire::Decoder(
          Crig::Operation::AudioGeneration,
          Bytes,
          Crig::HttpClient::WireFrame,
          Crig::Wire::Out(
            Crig::Operation::AudioGeneration,
            Crig::Wire::Infallible,
            Crig::AudioGenerationResponse,
            Crig::Operation::AudioGeneration::Fold,
          ),
        )
          getter body : SpeechBody

          def initialize(@body : SpeechBody = SpeechBody::OpenAi)
          end

          def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(Bytes)
            # Interpretation selects raw audio or JSON decoding from the
            # dialect, so the framing never decides it: a text frame is read
            # as bytes here.
            Crig::Wire::WireEvent(Bytes).known(frame.bytes || frame.as_str.to_slice)
          end

          def decode(
            event : Bytes,
            writer : Crig::Wire::Out(
              Crig::Operation::AudioGeneration,
              Crig::Wire::Infallible,
              Crig::AudioGenerationResponse,
              Crig::Operation::AudioGeneration::Fold,
            ),
          ) : Crig::Wire::Flow
            audio = if @body.hyperbolic?
                      decode_envelope(event)
                    else
                      # OpenAI and xAI answer with the audio itself.
                      event
                    end
            writer.end(Crig::AudioGenerationResponse.new(audio))
          end

          # Hyperbolic wraps the audio, base64-encoded, in a JSON envelope.
          private def decode_envelope(event : Bytes) : Bytes
            reply = begin
              SpeechReply.from_json_value(JSON.parse(String.new(event)))
            rescue error : JSON::ParseException
              raise Crig::ProviderError.response(error.message || "invalid speech reply")
            end
            audio = Base64.decode(reply.audio)
            # BASE64_STANDARD upstream requires the standard alphabet,
            # canonical padding and zero trailing bits. Crystal also accepts
            # URL-safe symbols, missing padding and whitespace; a canonical
            # round trip refuses those without changing the decoded bytes.
            unless Base64.strict_encode(audio) == reply.audio
              raise Crig::ProviderError.response("invalid canonical base64 audio")
            end
            audio
          rescue error : Base64::Error
            raise Crig::ProviderError.response(error.message || "invalid audio data")
          end
        end
      end
    end
  end
end
