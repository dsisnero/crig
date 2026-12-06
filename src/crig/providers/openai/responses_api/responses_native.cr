require "json"

module Crig::Providers::OpenAI
  # Lenient canonical projections of the raw Responses items and terminal facts.
  # Pinned responses_api/streaming.rs; provider items themselves stay unmodified.
  module ResponsesNative
    alias C = Crig::Completion

    # The item's field reads are the shared `JSONUtils::Lenient` vocabulary.
    def self.value(item : JSON::Any, key : String) : JSON::Any?
      Crig::JSONUtils::Lenient.get(item, key)
    end

    def self.str(item : JSON::Any, key : String) : String?
      Crig::JSONUtils::Lenient.str(item, key)
    end

    def self.array(item : JSON::Any, key : String) : Array(JSON::Any)
      Crig::JSONUtils::Lenient.arr(item, key)
    end

    def self.id(item : JSON::Any) : String?
      str(item, "id").presence
    end

    def self.index(item : JSON::Any, key : String = "output_index") : UInt64?
      value(item, key).try(&.as_i?).try { |index| index >= 0 ? index.to_u64 : nil }
    end

    def self.arguments(item : JSON::Any) : String?
      if str(item, "type") == "custom_tool_call"
        return str(item, "input").try { |input| {"input" => input}.to_json }
      end
      arguments = value(item, "arguments")
      return unless arguments
      return if arguments.raw.nil?
      arguments.as_s?.try(&.presence) || (arguments.as_s?.nil? ? arguments.to_json : nil)
    end

    def self.texts(item : JSON::Any, key : String) : Array(String)
      if text = str(item, key)
        return [text]
      end
      array(item, key).compact_map { |part| part.as_s? || str(part, "text") || str(part, "refusal") }
    end

    def self.text(item : JSON::Any) : String
      case str(item, "type")
      when "message" then texts(item, "content").join
      when "reasoning"
        summary = texts(item, "summary")
        (summary.empty? ? texts(item, "content") : summary).join("\n\n")
      else ""
      end
    end

    def self.stating(item : JSON::Any, kind : ResponsesSlot::Kind, text : String) : JSON::Any
      fields = item.as_h.dup
      key = kind.message? ? "content" : "summary"
      part = {"type" => JSON::Any.new(kind.message? ? "output_text" : "summary_text"), "text" => JSON::Any.new(text)}
      part["annotations"] = JSON::Any.new([] of JSON::Any) if kind.message?
      fields[key] = JSON::Any.new([JSON::Any.new(part)])
      JSON::Any.new(fields)
    end

    def self.finish(response : JSON::Any) : Crig::Operation::Finish
      reason, error = finish_reason(response)
      Crig::Operation::Finish.new(usage: usage(value(response, "usage") || JSON::Any.new(nil)), reason: reason, response_id: id(response), model: str(response, "model").presence, error: error)
    end

    def self.finish_reason(response : JSON::Any) : {C::FinishReason, String?}
      reason = value(response, "incomplete_details").try { |details| str(details, "reason") }.presence
      status = str(response, "status")
      case status
      when nil, "completed" then {C::FinishReason.from_wire("stop"), nil}
      when "incomplete"     then incomplete_reason(reason)
      when "failed", "cancelled"
        message = value(response, "error").try { |error| [str(error, "code"), str(error, "message")].compact.join(": ") }.presence
        {C::FinishReason.new(C::FinishReason::Kind::Other, status), message || "Response #{status}"}
      when "queued", "in_progress"
        {C::FinishReason.new(C::FinishReason::Kind::Other, status), "Response ended while #{status}"}
      else
        {C::FinishReason.new(C::FinishReason::Kind::Other, status), "Response ended with the unknown status `#{status}`"}
      end
    end

    private def self.incomplete_reason(reason : String?) : {C::FinishReason, String?}
      case reason
      when "max_output_tokens" then {C::FinishReason.from_wire("length"), nil}
      when "content_filter"    then {C::FinishReason.from_wire("content_filter"), nil}
      when nil                 then {C::FinishReason.new(C::FinishReason::Kind::Other, "incomplete"), "Response incomplete without a provider reason"}
      else                          {C::FinishReason.new(C::FinishReason::Kind::Other, "incomplete: #{reason}"), "Response incomplete: #{reason}"}
      end
    end

    def self.usage(usage : JSON::Any) : C::Usage
      C::Usage.new(
        input_tokens: count(usage, "/input_tokens"),
        output_tokens: count(usage, "/output_tokens"),
        total_tokens: count(usage, "/total_tokens"),
        cached_input_tokens: count(usage, "/input_tokens_details/cached_tokens"),
        cache_creation_input_tokens: count(usage, "/input_tokens_details/cache_write_tokens"),
        reasoning_tokens: count(usage, "/output_tokens_details/reasoning_tokens"),
        cost: reported_cost(usage),
      )
    end

    # A counter the reply may spell as a number or a numeric string (upstream
    # `usage_of`'s pointer reads).
    private def self.count(usage : JSON::Any, pointer : String) : UInt64?
      Crig::JSONUtils::Lenient.as_u64_lenient(Crig::JSONUtils::Lenient.at(usage, pointer))
    end

    private def self.reported_cost(usage : JSON::Any) : C::Cost?
      ticks = Crig::JSONUtils::Lenient.u64(usage, "cost_in_usd_ticks")
      total = ticks ? ticks.to_f64 / 1e10 : Crig::JSONUtils::Lenient.f64(usage, "cost")
      C::Cost.from_total(total) if total && total.finite?
    end
  end
end
