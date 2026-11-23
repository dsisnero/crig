module Crig
  module Providers
    module Cohere
      module Streaming
        struct MessageContentDelta
          include JSON::Serializable

          getter text : String?
        end

        struct MessageToolFunctionDelta
          include JSON::Serializable

          getter name : String?
          getter arguments : String?
        end

        struct MessageToolCallDelta
          include JSON::Serializable

          getter id : String?
          getter function : MessageToolFunctionDelta?
        end

        struct MessageDelta
          include JSON::Serializable

          getter content : MessageContentDelta?
          getter tool_calls : MessageToolCallDelta?
        end

        struct Delta
          include JSON::Serializable

          getter message : MessageDelta?
        end

        struct MessageEndDelta
          include JSON::Serializable

          getter usage : Usage?
        end

        struct StreamingCompletionResponse
          include JSON::Serializable
          include Crig::Completion::GetTokenUsage

          getter usage : Usage?

          def initialize(@usage : Usage? = nil)
          end

          # The terminal record's usage, mapped the way the unary reply's is
          # (upstream `streaming.rs` maps it with the same `From<&Usage>`), so a
          # streamed turn and a buffered one report the same counts.
          def token_usage : Crig::Completion::Usage?
            @usage.try(&.completion_usage)
          end
        end

        struct StreamingEvent
          KNOWN_EVENT_TYPES = [
            "message-start",
            "content-start",
            "content-delta",
            "content-end",
            "tool-plan",
            "tool-call-start",
            "tool-call-delta",
            "tool-call-end",
            "message-end",
          ]

          enum Kind
            MessageStart
            ContentStart
            ContentDelta
            ContentEnd
            ToolPlan
            ToolCallStart
            ToolCallDelta
            ToolCallEnd
            MessageEnd
          end

          getter kind : Kind
          getter delta : Delta?
          getter message_end_delta : MessageEndDelta?

          def initialize(@kind : Kind, @delta : Delta? = nil, @message_end_delta : MessageEndDelta? = nil)
          end

          # Returns nil for a provider event introduced after this client version.
          # A malformed frame, or malformed payload for an event this client knows,
          # remains an error so callers do not silently lose valid protocol data.
          def self.classify(data : String) : self?
            value = JSON.parse(data)
            event_type = value.as_h["type"]?.try(&.as_s?)
            raise Crig::ProviderError.response("Cohere streaming event is missing a string type") unless event_type
            return unless KNOWN_EVENT_TYPES.includes?(event_type)

            from_json_value(value)
          rescue ex
            raise ex if ex.is_a?(Crig::ProviderError)
            # A frame that is not JSON is a parse failure; a known event whose
            # payload does not fit its schema is a data-level defect of the
            # reply.
            raise Crig::ProviderError.response("Invalid Cohere streaming event: #{ex.message}") if ex.is_a?(JSON::SerializableError)
            raise Crig::ProviderError.json(ex) if ex.is_a?(JSON::ParseException)
            raise Crig::ProviderError.response("Invalid Cohere streaming event: #{ex.message}")
          end

          def self.from_json_value(value : JSON::Any) : self
            hash = value.as_h
            case hash["type"].as_s
            when "message-start" then new(Kind::MessageStart)
            when "content-start" then new(Kind::ContentStart)
            when "content-delta" then new(Kind::ContentDelta, hash["delta"]?.try { |entry| Delta.from_json(entry.to_json) })
            when "content-end"   then new(Kind::ContentEnd)
            when "tool-plan"     then new(Kind::ToolPlan)
            when "tool-call-start"
              new(Kind::ToolCallStart, hash["delta"]?.try { |entry| Delta.from_json(entry.to_json) })
            when "tool-call-delta"
              new(Kind::ToolCallDelta, hash["delta"]?.try { |entry| Delta.from_json(entry.to_json) })
            when "tool-call-end" then new(Kind::ToolCallEnd)
            when "message-end"
              new(Kind::MessageEnd, nil, hash["delta"]?.try { |entry| MessageEndDelta.from_json(entry.to_json) })
            else
              raise Crig::ProviderError.response("Unknown Cohere streaming event type")
            end
          end
        end
      end
    end
  end
end
