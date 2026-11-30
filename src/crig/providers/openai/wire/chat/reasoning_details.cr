module Crig::Providers::OpenAI::Wire::Chat
  # Shared pin merge: text/summary append by type/index, encrypted entries stay whole.
  module ReasoningDetails
    # ameba:disable Metrics/CyclomaticComplexity
    def self.merge(message : Hash(String, JSON::Any), details : Array(JSON::Any)) : Nil
      stored = message["reasoning_details"]?
      return if stored && !stored.as_a?
      merged = stored.try(&.as_a?) || [] of JSON::Any
      message["reasoning_details"] = JSON::Any.new(merged)
      details.each do |detail|
        fields = detail.as_h?
        kind = fields.try(&.["type"]?).try(&.as_s?)
        last = merged.last?
        last_fields = last.try(&.as_h?)
        continues = last_fields && fields &&
                    (kind == "reasoning.text" || kind == "reasoning.summary") &&
                    last_fields["type"]?.try(&.as_s?) == kind &&
                    last_fields["index"]? == fields["index"]?
        unless continues && last_fields && fields
          merged << detail
          next
        end

        fields.each do |key, value|
          existing = last_fields[key]?
          if (key == "text" || key == "summary") &&
             (text = existing.try(&.as_s?)) && (more = value.as_s?)
            last_fields[key] = JSON::Any.new(text + more)
          elsif existing.nil? || existing.raw.nil? || existing.as_s? == ""
            last_fields[key] = value
          end
        end
      end
    end
    # ameba:enable Metrics/CyclomaticComplexity
  end
end
