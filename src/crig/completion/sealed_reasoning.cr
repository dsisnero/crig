module Crig
  module Completion
    # A value only its issuer may read: reasoning, whose signatures, encrypted
    # payloads and ids mean something only to the service that produced them.
    # Mirrors upstream `Sealed<Reasoning>`; a wire encoding a request opens
    # each sealed value with the issuers it replays, and a value another
    # service issued does not open, so it is not sent.
    #
    # Serializes the issuer beside the flattened reasoning
    # (`{"issuer":…, "id":…, "content":[…]}`). The issuer is required on the
    # way back in, so reasoning persisted before it was sealed (naming a
    # `provider`, or no issuer at all) does not load.
    struct SealedReasoning
      getter issuer : Issuer
      getter value : Reasoning

      def initialize(@issuer : Issuer, @value : Reasoning)
      end

      def self.new(issuer : String, value : Reasoning) : self
        new(Issuer.new(issuer), value)
      end

      # The value, when `to` accepts its issuer ([`Issuer#accepts`]).
      def open(to : Issuer) : Reasoning?
        to.accepts(@issuer) ? @value : nil
      end

      # The value, when any of `issuers` accepts its issuer.
      def open_for(issuers : Enumerable(Issuer)) : Reasoning?
        issuers.any?(&.accepts(@issuer)) ? @value : nil
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "issuer", @issuer.name
          json.field "id", @value.id
          json.field "content" do
            json.array do
              @value.content.each(&.to_json(json))
            end
          end
        end
      end

      def self.from_json(string : String) : self
        from_json(JSON.parse(string))
      end

      def self.from_json(value : JSON::Any) : self
        object = value.as_h? || raise MessageError.new("Sealed reasoning must be a JSON object")
        issuer = object["issuer"]?.try(&.as_s?)
        unless issuer
          raise MessageError.new("Sealed reasoning requires an issuer")
        end

        contents = object["content"]?.try(&.as_a?).try do |items|
          items.map { |item| ReasoningContent.from_json(item.to_json) }
        end || [] of ReasoningContent
        new(Issuer.new(issuer), Reasoning.new(contents, object["id"]?.try(&.as_s?)))
      end
    end

    struct Reasoning
      # This reasoning, readable only by `issuer`.
      def sealed(issuer : Issuer | String) : SealedReasoning
        SealedReasoning.new(issuer.is_a?(Issuer) ? issuer : Issuer.new(issuer), self)
      end
    end
  end
end
