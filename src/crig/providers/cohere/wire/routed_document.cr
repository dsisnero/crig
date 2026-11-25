require "json"
require "./frame_shape"
require "../../../wire/document"

module Crig
  module Providers
    module Cohere
      module Wire
        # The reassembler of a reply on either Cohere API (upstream
        # `providers/cohere/wire/document.rs`): it hands each frame to the
        # reassembler of the API whose shape it has, as the decoder routes it, and
        # the reply's document is the native API's once a native frame arrived.
        #
        # The API's own documents are the parameters: the native chat response
        # (`ChatDocument`) and the Compatibility API's `chat.completion`
        # (`OpenAI::Wire::Chat::ChatDocument`).
        class RoutedDocument
          include Crig::Wire::Document::Reassemble(Crig::HttpClient::WireFrame)

          # Whether a native frame arrived, which makes the reply the native
          # API's.
          @native_seen = false

          def initialize(
            @native_api : Crig::Wire::Document::Reassemble(Crig::HttpClient::WireFrame),
            @compatibility_api : Crig::Wire::Document::Reassemble(Crig::HttpClient::WireFrame),
          )
          end

          def absorb(frame : Crig::HttpClient::WireFrame) : Nil
            case FrameShape.of(frame.as_str)
            in .native?
              @native_seen = true
              @native_api.absorb(frame)
            in .compatibility?
              @compatibility_api.absorb(frame)
            in .error?
              # The error body is the decoder's failure, no part of a reply.
              nil
            end
          end

          def finish : JSON::Any
            @native_seen ? @native_api.finish : @compatibility_api.finish
          end
        end
      end
    end
  end
end
