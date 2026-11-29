module Crig::Providers::OpenAI::Wire::Chat
  # Pinned Chat::base appends raw tools without parsing or sanitizing them.
  # This shares the typed field builder while preserving native tool JSON,
  # ordering and duplicates. The caller's params are never mutated.
  module PassthroughTools
    def self.merge(params : JSON::Any?, tools : Array(Crig::Providers::OpenAI::Chat::ToolDefinition)) : JSON::Any?
      object = params.try(&.as_h?)
      return params unless object && object.has_key?("tools")

      value = object["tools"]
      raw = value.raw.nil? ? [] of JSON::Any : value.as_a?
      raw ||= raise Crig::EncodeError.request(
        "Invalid OpenAI Chat Completions `additional_params.tools` payload: expected an array"
      )
      combined = tools.map(&.to_json_value) + raw
      fields = object.dup
      if combined.empty?
        fields.delete("tools")
      else
        fields["tools"] = JSON::Any.new(combined)
      end
      Crig::Completion::AdditionalParams.normalize(JSON::Any.new(fields))
    end
  end
end
