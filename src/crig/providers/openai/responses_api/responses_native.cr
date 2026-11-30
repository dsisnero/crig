require "json"

module Crig::Providers::OpenAI
  # Lenient canonical projections of the raw Responses items and terminal facts.
  # Pinned responses_api/streaming.rs; provider items themselves stay unmodified.
  module ResponsesNative
    alias C = Crig::Completion

    def self.value(item : JSON::Any, key : String) : JSON::Any?
      item.as_h?.try(&.[key]?)
    end

    def self.str(item : JSON::Any, key : String) : String?
      value(item, key).try(&.as_s?)
    end

    def self.array(item : JSON::Any, key : String) : Array(JSON::Any)
      value(item, key).try(&.as_a?) || [] of JSON::Any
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
      input = value(usage, "input_tokens_details") || JSON::Any.new(nil)
      output = value(usage, "output_tokens_details") || JSON::Any.new(nil)
      C::Usage.new(
        input_tokens: Crig::JSONUtils.lenient_u64(value(usage, "input_tokens")),
        output_tokens: Crig::JSONUtils.lenient_u64(value(usage, "output_tokens")),
        total_tokens: Crig::JSONUtils.lenient_u64(value(usage, "total_tokens")),
        cached_input_tokens: Crig::JSONUtils.lenient_u64(value(input, "cached_tokens")),
        cache_creation_input_tokens: Crig::JSONUtils.lenient_u64(value(input, "cache_write_tokens")),
        reasoning_tokens: Crig::JSONUtils.lenient_u64(value(output, "reasoning_tokens")),
        cost: reported_cost(usage),
      )
    end

    private def self.reported_cost(usage : JSON::Any) : C::Cost?
      ticks = value(usage, "cost_in_usd_ticks").try(&.as_i?).try { |count| count >= 0 ? count : nil }
      cost = value(usage, "cost")
      total = ticks ? ticks.to_f64 / 1e10 : cost.try { |amount| amount.as_f? || amount.as_i?.try(&.to_f64) }
      C::Cost.from_total(total) if total && total.finite?
    end
  end
end
