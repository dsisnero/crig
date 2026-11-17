require "json"
require "../../../../completion/message"

module Crig
  module Providers
    module OpenAI
      module Wire
        module Chat
          # One structured reasoning detail a gateway forwards from its
          # upstream (upstream `providers::openai::completion::ReasoningDetails`,
          # #2538): replayable text with its signature, a summary, or an opaque
          # encrypted blob. The fields are the wire's, so the same value is
          # decoded from a reply and written back on replay.
          struct ReasoningDetail
            enum Kind
              Text
              Summary
              Encrypted
            end

            getter kind : Kind
            getter id : String?
            # The provider's own numbering across the message's details, and the
            # format the provider tagged them with. Both are passed through.
            getter format : String?
            getter index : Int32?
            getter text : String?
            getter signature : String?
            getter data : String?
            getter summary : String?

            def initialize(
              @kind : Kind,
              @id : String? = nil,
              @format : String? = nil,
              @index : Int32? = nil,
              @text : String? = nil,
              @signature : String? = nil,
              @data : String? = nil,
              @summary : String? = nil,
            )
            end

            # One core reasoning part as the detail a structured-replay dialect
            # accepts (upstream `assistant_content_to_messages`): a text part
            # keeps its signature, a summary keeps its text, and an
            # encrypted/redacted part keeps its opaque payload.
            def self.from_content(
              content : Crig::Completion::ReasoningContent,
              id : String?,
              index : Int32,
            ) : self
              case content.kind
              in .text?
                new(Kind::Text, id: id, index: index, text: content.text, signature: content.signature)
              in .summary?
                new(Kind::Summary, id: id, index: index, summary: content.summary)
              in .encrypted?, .redacted?
                new(Kind::Encrypted, id: id, index: index, data: content.data)
              end
            end

            # Decode a modeled detail, or `nil` for an unrecognized or invalid
            # shape (upstream `typed_detail`).
            def self.from_json_value(value : JSON::Any) : self?
              object = value.as_h?
              return unless object

              id = object["id"]?.try(&.as_s?)
              format = object["format"]?.try(&.as_s?)
              index = object["index"]?.try(&.as_i?)
              case object["type"]?.try(&.as_s?)
              when "reasoning.text"
                new(Kind::Text,
                  id: id,
                  format: format,
                  index: index,
                  text: object["text"]?.try(&.as_s?),
                  signature: object["signature"]?.try(&.as_s?))
              when "reasoning.summary"
                summary = object["summary"]?.try(&.as_s?)
                return unless summary

                new(Kind::Summary, id: id, format: format, index: index, summary: summary)
              when "reasoning.encrypted"
                data = object["data"]?.try(&.as_s?)
                return unless data

                new(Kind::Encrypted, id: id, format: format, index: index, data: data)
              end
            end

            # This detail as the wire's own shape. The optional fields are
            # written even when absent, as upstream's derive writes them.
            def to_json_value : JSON::Any
              Crig::Providers::OpenAI.build_json_any do |json|
                json.object do
                  case @kind
                  in .text?
                    json.field "type", "reasoning.text"
                    write_shared(json)
                    json.field "text", @text
                    json.field "signature", @signature
                  in .summary?
                    json.field "type", "reasoning.summary"
                    write_shared(json)
                    json.field "summary", @summary
                  in .encrypted?
                    json.field "type", "reasoning.encrypted"
                    write_shared(json)
                    json.field "data", @data
                  end
                end
              end
            end

            private def write_shared(json : JSON::Builder) : Nil
              json.field "id", @id
              json.field "format", @format
              json.field "index", @index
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
