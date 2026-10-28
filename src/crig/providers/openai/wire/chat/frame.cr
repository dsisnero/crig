require "json"
require "../../completion"

module Crig
  module Providers
    module OpenAI
      module Wire
        module Chat
          # One chat-completions frame (upstream `wire::dto::ChatFrame`,
          # #2617): a streamed chunk, or the unary body that shares its shape.
          struct ChatFrame
            getter object : String?
            getter id : String?
            getter model : String?
            getter choices : Array(ChatChoice)
            getter usage : Crig::Providers::OpenAI::OpenAIUsage?

            def initialize(
              @object : String? = nil,
              @id : String? = nil,
              @model : String? = nil,
              @choices : Array(ChatChoice) = [] of ChatChoice,
              @usage : Crig::Providers::OpenAI::OpenAIUsage? = nil,
            )
            end

            # Decode one frame. A recognized shape whose fields do not decode
            # is a parse failure, which the classifier reports as corrupt.
            def self.decode(data : String) : self
              object = JSON.parse(data).as_h?
              unless object
                raise JSON::ParseException.new("a chat frame must be a JSON object", 0, 0)
              end

              new(
                object: object["object"]?.try(&.as_s?),
                id: object["id"]?.try(&.as_s?),
                model: object["model"]?.try(&.as_s?),
                choices: choices(object["choices"]?),
                usage: usage(object["usage"]?),
              )
            rescue error : TypeCastError
              raise JSON::ParseException.new("a chat frame carries a field of the wrong shape: #{error.message}", 0, 0)
            end

            private def self.choices(value : JSON::Any?) : Array(ChatChoice)
              return [] of ChatChoice if value.nil? || value.raw.nil?

              array = value.as_a? || raise JSON::ParseException.new("`choices` must be an array", 0, 0)
              array.map { |entry| ChatChoice.decode(entry) }
            end

            private def self.usage(value : JSON::Any?) : Crig::Providers::OpenAI::OpenAIUsage?
              return if value.nil? || value.raw.nil?

              Crig::Providers::OpenAI::OpenAIUsage.from_json(value.to_json)
            end

            # Whether this frame is the unary `chat.completion` body. An
            # explicit tag decides it; without one, a choice carrying a whole
            # `message` rather than a `delta` is the body (several gateways
            # omit the tag). A dialect that streams a `message` beside its
            # delta keeps its `chat.completion.chunk` tag, so it stays a chunk.
            def whole? : Bool
              if tag = @object
                tag == "chat.completion"
              else
                @choices.any? { |choice| !choice.message.nil? }
              end
            end

            # The primary candidate: the choice whose index is absent or zero.
            def primary : ChatChoice?
              @choices.find { |choice| choice.index.nil? || choice.index == 0 }
            end
          end

          # One choice of a chat frame, streamed or whole (upstream
          # `wire::dto::ChatChoice`, #2617).
          struct ChatChoice
            getter delta : Crig::Providers::OpenAI::Chat::Streaming::Delta
            # A unary body's whole assistant message; a streamed chunk carries
            # `delta` instead.
            getter message : Crig::Providers::OpenAI::Chat::Message?
            getter finish_reason : String?
            # The upstream provider's own spelling, forwarded by gateways such
            # as OpenRouter; a direct provider omits it.
            getter native_finish_reason : String?
            # Which candidate this is; absent is read as candidate 0.
            getter index : Int32?

            def initialize(
              @delta : Crig::Providers::OpenAI::Chat::Streaming::Delta = Crig::Providers::OpenAI::Chat::Streaming::Delta.new,
              @finish_reason : String? = nil,
              @native_finish_reason : String? = nil,
              @index : Int32? = nil,
              @message : Crig::Providers::OpenAI::Chat::Message? = nil,
            )
            end

            def self.decode(value : JSON::Any) : self
              object = value.as_h? || raise JSON::ParseException.new("a chat choice must be a JSON object", 0, 0)
              new(
                delta: delta(object["delta"]?),
                finish_reason: reason(object["finish_reason"]?),
                native_finish_reason: reason(object["native_finish_reason"]?),
                index: index(object["index"]?),
                message: message(object["message"]?),
              )
            end

            # Absent is candidate 0; a present index that is not an integer is
            # a shape the wire cannot carry.
            private def self.index(value : JSON::Any?) : Int32?
              return if value.nil? || value.raw.nil?

              value.as_i? || raise JSON::ParseException.new("a chat choice index must be an integer", 0, 0)
            end

            private def self.message(value : JSON::Any?) : Crig::Providers::OpenAI::Chat::Message?
              return if value.nil? || value.raw.nil?

              Crig::Providers::OpenAI::Chat::Message.from_json_value(value)
            end

            private def self.delta(value : JSON::Any?) : Crig::Providers::OpenAI::Chat::Streaming::Delta
              return Crig::Providers::OpenAI::Chat::Streaming::Delta.new if value.nil? || value.raw.nil?

              Crig::Providers::OpenAI::Chat::Streaming::Delta.from_json_value(value)
            end

            private def self.reason(value : JSON::Any?) : String?
              value.try(&.as_s?).presence
            end
          end
        end
      end
    end
  end
end
