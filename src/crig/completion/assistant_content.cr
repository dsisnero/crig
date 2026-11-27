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
      # Legacy issuer consumed by provider replay readers until Phase 6
      # replaces them with target-aware native replay (plans/v44.md).
      getter reasoning_issuer : Issuer?

      def initialize(
        @kind : Kind,
        @text : Text? = nil,
        @tool_call : ToolCall? = nil,
        @reasoning : Reasoning? = nil,
        @image : Image? = nil,
        @reasoning_issuer : Issuer? = nil,
        @opaque : Opaque? = nil,
      )
      end

      def self.text(text : String, additional_params : JSON::Any? = nil) : self
        new(Kind::Text, text: Text.new(text, additional_params))
      end

      def self.tool_call(id : String, name : String, arguments : JSON::Any) : self
        new(
          Kind::ToolCall,
          nil,
          ToolCall.new(id, ToolFunction.new(name, arguments)),
        )
      end

      def self.tool_call_with_call_id(id : String, call_id : String, name : String, arguments : JSON::Any) : self
        new(
          Kind::ToolCall,
          nil,
          ToolCall.new(id, ToolFunction.new(name, arguments), provider: ProviderCallId.new(call_id)),
        )
      end

      def self.reasoning(reasoning : String, issuer : Issuer? = nil) : self
        new(Kind::Reasoning, reasoning: Reasoning.new(reasoning), reasoning_issuer: issuer)
      end

      # Reasoning sealed to the service that issued it.
      def self.sealed_reasoning(sealed : SealedReasoning) : self
        new(Kind::Reasoning, reasoning: sealed.value, reasoning_issuer: sealed.issuer)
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
                       {"v1", "call", call.local? ? "~local" : call.id, call.function.name, call.function.arguments, call.function.invalid_arguments}.to_json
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
            if native = reasoning.native
              json.field "native", native
            end
            if issuer = @reasoning_issuer
              json.field "issuer", issuer.name
            end
            if id = reasoning.id
              json.field "id", id
            end
            json.field "content" do
              json.array do
                reasoning.content.each(&.to_json(json))
              end
            end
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
        value = JSON::Any.new(pull)
        object = value.as_h? || raise MessageError.new("Assistant content must be a JSON object")
        type = object["type"]?.try(&.as_s?) || raise MessageError.new("Assistant content requires a type tag")

        block = case type
                when "opaque"
                  new(Kind::Opaque, opaque: Opaque.from_json(value.to_json))
                when "text"
                  text = object["text"]?.try(&.as_s?) || raise MessageError.new("Tagged assistant text content requires text")
                  self.text(text, object["additional_params"]?)
                when "toolcall"
                  new(Kind::ToolCall, tool_call: ToolCall.from_json(value.to_json))
                when "reasoning"
                  contents = object["content"]?.try(&.as_a?).try do |items|
                    items.map { |item| ReasoningContent.from_json(item.to_json) }
                  end || raise MessageError.new("Tagged assistant reasoning content requires content")
                  issuer = object["issuer"]?.try(&.as_s?).try { |name| Issuer.new(name) }
                  new(Kind::Reasoning, reasoning: Reasoning.new(contents, object["id"]?.try(&.as_s?)), reasoning_issuer: issuer)
                when "image"
                  data = object["data"]? || raise MessageError.new("Tagged assistant image content requires data")
                  media_type = object["media_type"]?.try(&.as_s?).try { |name| StoredMedia.parse(ImageMediaType, name) }
                  detail = object["detail"]?.try(&.as_s?).try { |name| ImageDetail.parse(name.capitalize) }
                  new(Kind::Image, image: Image.new(DocumentSourceKind.from_json(data.to_json), media_type, detail, object["additional_params"]?))
                else
                  raise MessageError.new("Unknown assistant content type: #{type}")
                end
        block.native = object["native"]?.try { |metadata| Native.lenient(metadata) }
        block
      end
    end
  end
end
