require "./family_descriptor"
require "./handler_key"

module Crig
  module Effect
    # What a handler advertises about itself (upstream
    # `effect::HandlerDescriptor`, #2538): the key it is registered under, the
    # family it serves with that family's metadata, and the interceptor names a
    # replay validates its layer stack against.
    struct HandlerDescriptor
      # The key the handler is registered under.
      getter key : HandlerKey
      # The family and its advertised metadata.
      getter family : FamilyDescriptor
      # Interceptor names in outermost-first order; empty for a handler without
      # layers.
      getter layers : Array(String)

      def initialize(@key : HandlerKey, @family : FamilyDescriptor, @layers : Array(String) = [] of String)
      end

      # The descriptor's wire form: the key, the family with its metadata, and
      # the layer stack — written only when the handler has layers, as upstream's
      # `skip_serializing_if = "Vec::is_empty"` does.
      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "key", @key
          json.field "family" { @family.to_json(json) }
          unless @layers.empty?
            json.field "layers" do
              json.array { @layers.each { |layer| json.string(layer) } }
            end
          end
        end
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        key = value["key"]?
        raise Crig::ProviderError.response("A handler descriptor requires its key") if key.nil?

        family = value["family"]?
        raise Crig::ProviderError.response("A handler descriptor requires its family") if family.nil?

        new(
          HandlerKey.from(key.as_s),
          FamilyDescriptor.from_json(family.to_json),
          (value["layers"]?.try(&.as_a?) || [] of JSON::Any).map(&.as_s),
        )
      end
    end
  end
end
