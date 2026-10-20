require "../../../../completion"

module Crig
  module Providers
    module OpenAI
      module Wire
        module Chat
          # A classified Chat Completions frame (upstream
          # `providers::openai::wire::chat::ChatEvent`, #2617), limited to the
          # streamed half: a chunk, the `[DONE]` sentinel, or the wire's
          # in-band error envelope.
          struct ChatEvent
            enum Kind
              Chunk
              Done
              Failure
            end

            getter kind : Kind
            getter chunk : ChatFrame?
            getter failure : Crig::Completion::CompletionError?

            private def initialize(
              @kind : Kind,
              @chunk : ChatFrame? = nil,
              @failure : Crig::Completion::CompletionError? = nil,
            )
            end

            def self.chunk(frame : ChatFrame) : self
              new(Kind::Chunk, chunk: frame)
            end

            # The provider ended the stream.
            def self.done : self
              new(Kind::Done)
            end

            # The wire's error envelope, delivered with a 200 status.
            def self.failure(error : Crig::Completion::CompletionError) : self
              new(Kind::Failure, failure: error)
            end
          end
        end
      end
    end
  end
end
