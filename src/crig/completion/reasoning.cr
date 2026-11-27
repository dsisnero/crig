module Crig
  module Completion
    struct Reasoning
      @[JSON::Field(emit_null: false)]
      property native : Native? = nil

      getter id : String?
      getter content : Array(ReasoningContent)

      def initialize(@content : Array(ReasoningContent), @id : String? = nil)
      end

      def self.new(input : String) : self
        new_with_signature(input, nil)
      end

      def self.new_with_signature(input : String, signature : String?) : self
        new([ReasoningContent.text(input, signature)])
      end

      def optional_id(id : String?) : self
        reasoning = self.class.new(@content, id)
        reasoning.native = @native
        reasoning
      end

      def with_id(id : String) : self
        optional_id(id)
      end

      def with_signature(signature : String?) : self
        updated = @content.map do |item|
          if item.kind.text?
            text = item.text || ""
            ReasoningContent.text(text, signature)
          else
            item
          end
        end
        reasoning = self.class.new(updated, @id)
        reasoning.native = @native
        reasoning
      end

      def self.multi(input : Array(String)) : self
        new(input.map { |text| ReasoningContent.text(text) })
      end

      def self.redacted(data : String) : self
        new([ReasoningContent.redacted(data)])
      end

      def self.encrypted(data : String) : self
        new([ReasoningContent.encrypted(data)])
      end

      def self.summaries(input : Array(String)) : self
        new(input.map { |text| ReasoningContent.summary(text) })
      end

      def text : String
        Crig::Completion.reasoning_text(self)
      end

      def redacted? : Bool
        @content.any? { |item| item.kind.redacted? || item.kind.encrypted? }
      end

      def display_text : String
        @content.compact_map do |item|
          case item.kind
          in .text?
            item.text
          in .summary?
            item.summary
          in .redacted?
            item.data
          in .encrypted?
            nil
          end
        end.join('\n')
      end

      def first_text : String?
        item = @content.find(&.kind.text?)
        item ? item.text : nil
      end

      def first_signature : String?
        item = @content.find(&.kind.text?)
        item ? item.signature : nil
      end

      def encrypted_content : String?
        item = @content.find(&.kind.encrypted?)
        item ? item.data : nil
      end
    end
  end
end
