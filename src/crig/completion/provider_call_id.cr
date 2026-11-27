module Crig
  module Completion
    struct ProviderCallId
      getter call_id : String
      getter item_id : String?

      def initialize(@call_id : String, @item_id : String? = nil)
        raise MessageError.new("A provider call id cannot be empty") if @call_id.empty?
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "call_id", @call_id
          if item_id = @item_id
            json.field "item_id", item_id
          end
        end
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull)
        object = value.as_h? || raise MessageError.new("Provider call identity must be a JSON object")
        call_id = object["call_id"]?.try(&.as_s?) || raise MessageError.new("Provider call identity requires call_id")
        new(call_id, object["item_id"]?.try(&.as_s?))
      end
    end
  end
end
