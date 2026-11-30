require "../../../../completion"
require "json"

module Crig
  module Providers
    module OpenAI
      module Wire
        module Chat
          # A classified Chat Completions frame (upstream
          # `providers::openai::wire::chat::ChatEvent`, #2617): one streamed
          # chunk, the whole `chat.completion` body, a gateway's bare-string
          # reply, the `[DONE]` sentinel, or the wire's in-band error envelope.
          struct ChatEvent
            enum Kind
              Chunk
              Whole
              BareText
              Done
              Failure
            end

            getter kind : Kind
            getter chunk : JSON::Any?
            getter whole : JSON::Any?
            getter text : String?
            getter failure : Crig::ProviderError?

            private def initialize(
              @kind : Kind,
              @chunk : JSON::Any? = nil,
              @whole : JSON::Any? = nil,
              @text : String? = nil,
              @failure : Crig::ProviderError? = nil,
            )
            end

            def self.chunk(frame : JSON::Any) : self
              new(Kind::Chunk, chunk: frame)
            end

            # The whole `chat.completion` body: the same parts a stream of the
            # turn would have written, in one frame.
            def self.whole(frame : JSON::Any) : self
              new(Kind::Whole, whole: frame)
            end

            # A gateway's whole answer, sent as a bare JSON string.
            def self.bare_text(text : String) : self
              new(Kind::BareText, text: text)
            end

            # The provider ended the stream.
            def self.done : self
              new(Kind::Done)
            end

            # The wire's error envelope, delivered with a 200 status.
            def self.failure(error : Crig::ProviderError) : self
              new(Kind::Failure, failure: error)
            end
          end
        end
      end
    end
  end
end
