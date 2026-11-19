module Crig
  module Effect
    # The inputs of an embedding request (upstream `effect::EmbedInputs`, #2538):
    # the texts or the image bytes an embedding model's call embeds, tagged
    # `modality` with the inputs under `inputs`.
    struct EmbedInputs
      enum Kind
        Texts
        Images
      end

      getter kind : Kind
      # `Texts`: the documents to embed.
      getter documents : Array(String)?
      # `Images`: the image bytes to embed.
      getter bytes : Array(Bytes)?

      def initialize(
        @kind : Kind,
        @documents : Array(String)? = nil,
        @bytes : Array(Bytes)? = nil,
      )
      end

      # Text documents.
      def self.texts(documents : Array(String)) : self
        new(Kind::Texts, documents: documents)
      end

      # Image bytes.
      def self.images(bytes : Array(Bytes)) : self
        new(Kind::Images, bytes: bytes)
      end

      def texts? : Bool
        @kind.texts?
      end

      def images? : Bool
        @kind.images?
      end

      # The modality's wire spelling (upstream's
      # `#[serde(tag = "modality", content = "inputs", rename_all = "snake_case")]`).
      def to_wire : String
        case @kind
        in .texts?  then "texts"
        in .images? then "images"
        end
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "modality", to_wire
          json.field "inputs" do
            case @kind
            in .texts?
              json.array { (@documents || [] of String).each { |document| json.string(document) } }
            in .images?
              json.array do
                (@bytes || [] of Bytes).each { |image| json.array { image.each { |byte| json.number(byte) } } }
              end
            end
          end
        end
      end

      # A read-back restores the modality the tag names; one this build does not
      # know, or one without its inputs, is a parse failure rather than an empty
      # request.
      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        tag = value["modality"]?.try(&.as_s?)
        raise "EmbedInputs requires a modality tag" if tag.nil?

        inputs = value["inputs"]?.try(&.as_a?)
        raise "EmbedInputs requires its inputs" if inputs.nil?

        case tag
        when "texts"
          texts(inputs.map do |document|
            document.as_s? || raise "A text embedding input must be a string"
          end)
        when "images"
          images(inputs.map do |image|
            listed = image.as_a? || raise "An image embedding input must be a byte list"
            bytes = Bytes.new(listed.size)
            listed.each_with_index do |byte, index|
              bytes[index] = (byte.as_i? || raise "An image embedding input must be a byte list").to_u8
            end
            bytes
          end)
        else
          raise JSON::ParseException.new("Unknown embedding modality: #{tag.inspect}", 0, 0)
        end
      end
    end
  end
end
