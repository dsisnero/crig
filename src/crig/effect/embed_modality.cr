module Crig
  module Effect
    # Which modality an embedding handler serves (upstream
    # `effect::EmbedModality`, #2538).
    enum EmbedModality
      Text
      Image

      def name : String
        case self
        in .text?  then "text"
        in .image? then "image"
        end
      end

      def self.from_wire(value : String) : self
        case value
        when "text"  then Text
        when "image" then Image
        else
          raise Crig::ProviderError.response("Unknown embed modality: #{value}")
        end
      end

      def to_s(io : IO) : Nil
        io << name
      end

      def to_json(json : JSON::Builder) : Nil
        json.string(name)
      end

      def self.new(pull : JSON::PullParser) : self
        from_wire(pull.read_string)
      end
    end
  end
end
