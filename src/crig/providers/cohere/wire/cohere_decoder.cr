require "./frame_shape"

module Crig::Providers::Cohere::Wire
  alias CohereEvent = ChatEvent | Crig::Providers::OpenAI::Wire::Chat::ChatEvent | Crig::ProviderError

  # Frames choose their own native/Compatibility decoder by the pinned shape rule.
  class CohereDecoder < Crig::Wire::Decoder(Crig::Operation::Completion, CohereEvent, Crig::HttpClient::WireFrame, Writer)
    @native_seen = false

    def initialize(@native_api : ChatDecoder, @compatibility_api : Crig::Wire::Decoder(Crig::Operation::Completion, Crig::Providers::OpenAI::Wire::Chat::ChatEvent, Crig::HttpClient::WireFrame, Writer))
    end

    def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(CohereEvent)
      case FrameShape.of(frame.as_str)
      in .native?        then @native_api.classify(frame).map { |event| event.as(CohereEvent) }
      in .compatibility? then @compatibility_api.classify(frame).map { |event| event.as(CohereEvent) }
      in .error?         then Crig::Wire::WireEvent(CohereEvent).known(Crig::ProviderError.from_provider_body(frame.as_str).as(CohereEvent))
      end
    end

    def decode(event : CohereEvent, writer : Writer) : Crig::Wire::Flow
      case event
      in ChatEvent
        @native_seen = true
        @native_api.decode(event, writer)
      in Crig::Providers::OpenAI::Wire::Chat::ChatEvent then @compatibility_api.decode(event, writer)
      in Crig::ProviderError                            then raise event
      end
    end

    def eof(writer : Writer) : Crig::Wire::Flow
      @native_seen ? @native_api.eof(writer) : @compatibility_api.eof(writer)
    end
  end
end
