require "json"

module Crig
  module Providers
    module OpenAI
      module Wire
        module Chat
          # One structured reasoning detail a gateway forwards from its
          # upstream (upstream `providers::openai::completion::ReasoningDetails`,
          # #2538): replayable text with its signature, a summary, or an opaque
          # encrypted blob.
          struct ReasoningDetail
            enum Kind
              Text
              Summary
              Encrypted
            end

            getter kind : Kind
            getter id : String?
            getter text : String?
            getter signature : String?
            getter data : String?
            getter summary : String?

            def initialize(
              @kind : Kind,
              @id : String? = nil,
              @text : String? = nil,
              @signature : String? = nil,
              @data : String? = nil,
              @summary : String? = nil,
            )
            end

            # Decode a modeled detail, or `nil` for an unrecognized or invalid
            # shape (upstream `typed_detail`).
            def self.from_json_value(value : JSON::Any) : self?
              object = value.as_h?
              return unless object

              id = object["id"]?.try(&.as_s?)
              case object["type"]?.try(&.as_s?)
              when "reasoning.text"
                new(Kind::Text,
                  id: id,
                  text: object["text"]?.try(&.as_s?),
                  signature: object["signature"]?.try(&.as_s?))
              when "reasoning.summary"
                summary = object["summary"]?.try(&.as_s?)
                return unless summary

                new(Kind::Summary, id: id, summary: summary)
              when "reasoning.encrypted"
                data = object["data"]?.try(&.as_s?)
                return unless data

                new(Kind::Encrypted, id: id, data: data)
              end
            end

            # An encrypted detail as a whole reasoning block (upstream
            # `detail_reasoning`): it is the turn's own output, so writing it
            # as a reasoning part is what lets the blob replay next turn.
            def whole_reasoning : Crig::Completion::Reasoning?
              return unless kind.encrypted?
              payload = data
              return unless payload

              Crig::Completion::Reasoning.new(
                [Crig::Completion::ReasoningContent.encrypted(payload)],
                id.presence,
              )
            end

            # A non-empty text signature (upstream `reasoning_signature`).
            def text_signature : String?
              return unless kind.text?

              signature.presence
            end

            # Every modeled detail in a delta's raw `reasoning_details` array.
            def self.details(value : Array(JSON::Any)) : Array(self)
              value.compact_map { |entry| from_json_value(entry) }
            end
          end
        end
      end
    end
  end
end
