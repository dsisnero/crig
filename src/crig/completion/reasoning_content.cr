module Crig
  module Completion
    struct ReasoningContent
      enum Kind
        Text
        Encrypted
        Redacted
        Summary
      end

      getter kind : Kind
      getter text : String?
      getter signature : String?
      getter data : String?
      getter summary : String?

      def initialize(
        @kind : Kind,
        @text : String? = nil,
        @signature : String? = nil,
        @data : String? = nil,
        @summary : String? = nil,
      )
      end

      def self.text(text : String, signature : String? = nil) : self
        new(Kind::Text, text: text, signature: signature)
      end

      def self.encrypted(data : String) : self
        new(Kind::Encrypted, data: data)
      end

      def self.redacted(data : String) : self
        new(Kind::Redacted, data: data)
      end

      def self.summary(text : String) : self
        new(Kind::Summary, summary: text)
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          case @kind
          in .text?
            json.field "type", "text"
            json.field "content" do
              json.object do
                json.field "text", @text
                if signature = @signature
                  json.field "signature", signature
                end
              end
            end
          in .encrypted?
            json.field "type", "encrypted"
            json.field "content", @data
          in .redacted?
            json.field "type", "redacted"
            json.field "content" do
              json.object do
                json.field "data", @data
              end
            end
          in .summary?
            json.field "type", "summary"
            json.field "content", @summary
          end
        end
      end

      # ameba:disable Metrics/CyclomaticComplexity
      def self.new(pull : JSON::PullParser)
        type = nil
        text = nil
        signature = nil
        data = nil
        summary = nil

        pull.read_begin_object
        until pull.kind.end_object?
          key = pull.read_object_key
          case key
          when "type"
            type = pull.read_string
          when "content"
            case type
            when "text"
              pull.read_begin_object
              until pull.kind.end_object?
                nested_key = pull.read_object_key
                case nested_key
                when "text"
                  text = pull.read_string
                when "signature"
                  signature = pull.read_string
                else
                  pull.skip
                end
              end
              pull.read_end_object
            when "redacted"
              pull.read_begin_object
              until pull.kind.end_object?
                nested_key = pull.read_object_key
                if nested_key == "data"
                  data = pull.read_string
                else
                  pull.skip
                end
              end
              pull.read_end_object
            when "encrypted"
              data = pull.read_string
            when "summary"
              summary = pull.read_string
            else
              pull.skip
            end
          else
            pull.skip
          end
        end
        pull.read_end_object

        case type
        when "text"      then text(text || "", signature)
        when "encrypted" then encrypted(data || "")
        when "redacted"  then redacted(data || "")
        when "summary"   then summary(summary || "")
        else
          raise MessageError.new("Unknown reasoning content type: #{type}")
        end
      end
      # ameba:enable Metrics/CyclomaticComplexity
    end
  end
end
