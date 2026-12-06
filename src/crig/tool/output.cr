module Crig
  module Tool
    struct ToolOutput
      getter content : OneOrMany(Completion::ToolResultContent)

      def initialize(@content : OneOrMany(Completion::ToolResultContent))
      end

      def self.text(text : String) : self
        one(Completion::ToolResultContent.text(text))
      end

      def self.json(value : JSON::Any) : self
        one(Completion::ToolResultContent.json(value))
      end

      def self.content(content : OneOrMany(Completion::ToolResultContent)) : self
        new(content)
      end

      def self.one(content : Completion::ToolResultContent) : self
        new(OneOrMany(Completion::ToolResultContent).one(content))
      end

      def as_text : String?
        return unless @content.len == 1

        item = @content.first
        item.as_text?
      end

      def as_json : JSON::Any?
        return unless @content.len == 1

        item = @content.first
        item.as_json?
      end

      def as_content : OneOrMany(Completion::ToolResultContent)
        @content
      end

      def into_content : OneOrMany(Completion::ToolResultContent)
        @content
      end

      def render : String
        if text = as_text
          text
        elsif value = as_json
          value.to_json
        else
          # The content list itself, as upstream's `to_string(&self.content)`;
          # the placeholder stands in only when the content cannot be written.
          JSON.build { |json| to_json(json) }
        end
      rescue Crig::Completion::MessageError
        "<structured tool output>"
      end

      def to_s(io : IO) : Nil
        kinds = @content.to_a.map do |item|
          case item.kind
          in Completion::ToolResultContent::Kind::Text  then "text"
          in Completion::ToolResultContent::Kind::Image then "image"
          in Completion::ToolResultContent::Kind::Json  then "json"
          end
        end
        io << "ToolOutput(content_count: #{@content.len}, content_kinds: #{kinds})"
      end

      # Shape only: the content kinds and count, never the tool content.
      def inspect(io : IO) : Nil
        to_s(io)
      end

      def ==(other : self) : Bool
        @content.to_a == other.content.to_a
      end

      # The output's wire form (upstream's custom `Serialize`): the content list
      # itself, with no wrapper.
      def to_json(json : JSON::Builder) : Nil
        json.array { @content.each(&.to_json(json)) }
      end

      # A read-back goes through `content`, so an empty list is refused at the
      # boundary exactly as at construction (upstream's custom `Deserialize`).
      def self.new(pull : JSON::PullParser) : self
        content = Array(Crig::Completion::ToolResultContent).new(pull)
        raise Crig::ToolServerError.new("A tool output needs at least one content item") if content.empty?

        content(Crig::OneOrMany(Crig::Completion::ToolResultContent).many(content))
      end
    end

    module IntoToolOutput(T)
      abstract def into_tool_output : ToolOutput
    end
  end
end
