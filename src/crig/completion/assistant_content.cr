require "./stored_object"

module Crig
  module Completion
    struct AssistantContent
      enum Kind
        Text
        ToolCall
        Reasoning
        Image
        Opaque
      end

      getter kind : Kind
      getter text : Text?
      getter tool_call : ToolCall?
      getter reasoning : Reasoning?
      getter image : Image?
      getter opaque : Opaque?

      def initialize(
        @kind : Kind,
        @text : Text? = nil,
        @tool_call : ToolCall? = nil,
        @reasoning : Reasoning? = nil,
        @image : Image? = nil,
        @opaque : Opaque? = nil,
      )
      end

      def self.text(text : String) : self
        new(Kind::Text, text: Text.new(text))
      end

      def self.tool_call(id : String, name : ToolName | String, arguments : JSON::Any) : self
        new(
          Kind::ToolCall,
          nil,
          ToolCall.from_wire(id, ToolFunction.new(name, arguments)),
        )
      end

      def self.reasoning(reasoning : String) : self
        new(Kind::Reasoning, reasoning: Reasoning.new(reasoning))
      end

      def self.image_base64(data : String, media_type : ImageMediaType? = nil, detail : ImageDetail? = nil) : self
        new(Kind::Image, image: Image.new(DocumentSourceKind.base64(data), media_type, detail))
      end

      def self.opaque(opaque : Opaque) : self
        new(Kind::Opaque, opaque: opaque)
      end

      # Projection v1 is independent of serialization and provider metadata.
      def fingerprint : Fingerprint
        projection = case @kind
                     in .text?
                       {"v1", "text", @text.try(&.text)}.to_json
                     in .reasoning?
                       {"v1", "reasoning", @reasoning.try(&.text), @reasoning.try(&.redacted?)}.to_json
                     in .tool_call?
                       call = @tool_call || raise MessageError.new("Missing tool call")
                       {"v1", "call", call.id.local? ? "~local" : call.id.wire, call.function.name, call.function.arguments, call.function.invalid_arguments}.to_json
                     in .image?
                       image = @image || raise MessageError.new("Missing image")
                       {"v1", "image", image.media_type.try { |media| StoredMedia.stored(media) }, image.detail.try(&.to_s.downcase), image.data}.to_json
                     in .opaque?
                       {"v1", "opaque"}.to_json
                     end
        Fingerprint.of(JSON.parse(projection))
      end

      def canonical : self
        copy = self
        copy.native = nil
        copy
      end

      def with_native(item : JSON::Any) : self
        copy = self
        copy.native = Native.new(item, fingerprint)
        copy
      end

      def native_item : JSON::Any?
        stored = native
        stored.item if stored && stored.fingerprint == fingerprint
      end

      # An edited item's identity is still useful to replay's pairing rules.
      def stale_item : JSON::Any?
        stored = native
        stored.item if stored && stored.fingerprint != fingerprint
      end

      def native : Native?
        case @kind
        in .text?      then @text.try(&.native)
        in .tool_call? then @tool_call.try(&.native)
        in .reasoning? then @reasoning.try(&.native)
        in .image?     then @image.try(&.native)
        in .opaque?    then nil
        end
      end

      protected def native=(native : Native?) : Nil
        case @kind
        in .text?
          if part = @text
            part.native = native
            @text = part
          end
        in .tool_call?
          if part = @tool_call
            part.native = native
            @tool_call = part
          end
        in .reasoning?
          if part = @reasoning
            part.native = native
            @reasoning = part
          end
        in .image?
          if part = @image
            part.native = native
            @image = part
          end
        in .opaque?
          # Opaque already is the provider item.
        end
      end

      def answer? : Bool
        case @kind
        in .text?                then (@text.try { |value| !value.text.strip.empty? } || false)
        in .tool_call?, .image?  then true
        in .reasoning?, .opaque? then false
        end
      end

      def blank? : Bool
        case @kind
        in .text?               then (@text.try(&.text.strip.empty?) || false) && native_item.nil?
        in .reasoning?          then (@reasoning.try(&.redacted?) || @reasoning.try(&.text.strip.empty?) || false) && native_item.nil?
        in .opaque?             then !(@opaque.try(&.replay?) || false)
        in .tool_call?, .image? then false
        end
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          case @kind
          in .text?
            text = @text || raise MessageError.new("Assistant text content is missing text")
            json.field "type", "text"
            text.write_fields(json)
          in .tool_call?
            tool_call = @tool_call || raise MessageError.new("Assistant tool call content is missing its call")
            json.field "type", "toolcall"
            tool_call.write_fields(json)
          in .reasoning?
            reasoning = @reasoning || raise MessageError.new("Assistant reasoning content is missing reasoning")
            json.field "type", "reasoning"
            reasoning.write_fields(json)
          in .opaque?
            opaque = @opaque || raise MessageError.new("Missing opaque item")
            json.field "type", "opaque"
            json.field "item", opaque.item
            json.field "replay", opaque.replay?
          in .image?
            image = @image || raise MessageError.new("Assistant image content is missing image")
            json.field "type", "image"
            image.write_fields(json)
          end
        end
      end

      def self.new(pull : JSON::PullParser) : self
        object = StoredObject.new(pull, "Assistant content must be a JSON object")
        type = object.string?("type") || raise MessageError.new("Assistant content requires a type tag")

        block = case type
                when "opaque"
                  new(Kind::Opaque, opaque: object.decode(Opaque))
                when "text"
                  object.required("text", String, "Tagged assistant text content requires text")
                  new(Kind::Text, text: object.decode(Text))
                when "toolcall"
                  new(Kind::ToolCall, tool_call: object.decode(ToolCall))
                when "reasoning"
                  new(Kind::Reasoning, reasoning: object.decode(Reasoning))
                when "image"
                  data = object.required("data", DocumentSourceKind, "Tagged assistant image content requires data")
                  media_type = object.optional("media_type", String).try { |name| StoredMedia.parse(ImageMediaType, name) }
                  detail = object.optional("detail", String).try { |name| ImageDetail.parse(name.capitalize) }
                  new(Kind::Image, image: Image.new(data, media_type, detail))
                else
                  raise MessageError.new("Unknown assistant content type: #{type}")
                end
        block.native = object.raw("native").try { |metadata| Native.lenient(metadata) }
        block
      end
    end
  end
end
