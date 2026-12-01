module Crig::Providers::Anthropic::Wire
  # The pinned four-breakpoint budget, preserving native and raw tool markers.
  class MessagesCache
    def self.apply(wire : Messages, placed : Bool, top : JSON::Any?, system : Array(JSON::Any), messages : Array(JSON::Any), tools : Array(JSON::Any)) : Nil
      top = checked_top(top)
      remaining = budget(tools, top)
      top_ttl = top.try(&.as_h?).try(&.["ttl"]?).try(&.as_s?)
      prefix_ttl = wire.static_prefix_cache_ttl.try(&.to_wire)
      if prefix_ttl == "5m" && top_ttl == "1h"
        raise Crig::EncodeError.request("`with_static_prefix_cache_ttl(CacheTtl::FiveMinutes)` conflicts with the 1-hour top-level cache TTL: Anthropic requires 1h markers to precede 5-minute ones")
      end
      manual = wire.prompt_caching? || placed
      remaining = prefix(system, tools, ephemeral(prefix_ttl || top_ttl), remaining) if manual || prefix_ttl
      tail(messages) if manual && top.nil? && remaining > 0
      validate_order(tools, system, messages, top)
    end

    private def self.checked_top(top : JSON::Any?) : JSON::Any?
      return if top.nil? || top.raw.nil?
      fields = top.as_h?
      ttl = fields.try(&.["ttl"]?)
      unless fields.try(&.["type"]?).try(&.as_s?) == "ephemeral" && (ttl.nil? || ttl.raw.nil? || {"5m", "1h"}.includes?(ttl.as_s?))
        raise Crig::EncodeError.request("Invalid Anthropic `additional_params.cache_control` payload: #{top}")
      end
      top
    end

    private def self.budget(tools : Array(JSON::Any), top : JSON::Any?) : Int32
      tools.each do |tool|
        if fields = tool.as_h?
          fields.delete("cache_control") if fields["cache_control"]?.try(&.raw).nil?
        end
      end
      budget = 4 - (top ? 1 : 0)
      marked = tools.count { |tool| tool.as_h?.try(&.has_key?("cache_control")) }
      remaining = budget - marked
      raise Crig::EncodeError.request("Too many Anthropic tool `cache_control` markers: #{marked} exceeds the available prompt caching budget of #{budget}") if remaining < 0
      remaining
    end

    private def self.prefix(system : Array(JSON::Any), tools : Array(JSON::Any), marker : JSON::Any, remaining : Int32) : Int32
      tool = tools.reverse.find { |entry| entry.as_h? && entry.as_h["defer_loading"]? != JSON::Any.new(true) }
      if tool && !tool.as_h.has_key?("cache_control")
        raise Crig::EncodeError.request("Anthropic manual prompt caching requires a cache_control marker on the final non-deferred tool, but explicit tool markers exhaust the available cache point budget") if remaining == 0
        tool.as_h["cache_control"] = marker
        remaining -= 1
      end
      if remaining > 0 && (last = system.last?) && !last.as_h.has_key?("cache_control")
        last.as_h["cache_control"] = marker
        remaining -= 1
      end
      remaining
    end

    private def self.tail(messages : Array(JSON::Any)) : Nil
      last = messages.last?
      return unless last && last["role"].as_s != "assistant"
      if block = last["content"].as_a.last?.try(&.as_h?)
        block["cache_control"] = ephemeral(nil)
      end
    end

    private def self.validate_order(tools : Array(JSON::Any), system : Array(JSON::Any), messages : Array(JSON::Any), top : JSON::Any?) : Nil
      markers = (tools + system + messages.flat_map(&.["content"].as_a)).compact_map { |block| block.as_h?.try(&.["cache_control"]?) }
      markers << top if top
      short_seen = false
      markers.each do |marker|
        if marker.as_h?.try(&.["ttl"]?).try(&.as_s?) != "1h"
          short_seen = true
        elsif short_seen
          raise Crig::EncodeError.request("Anthropic cache_control markers with ttl `1h` must appear before markers with the default 5-minute TTL")
        end
      end
    end

    private def self.ephemeral(ttl : String?) : JSON::Any
      fields = {"type" => JSON::Any.new("ephemeral")}
      fields["ttl"] = JSON::Any.new(ttl) if ttl
      JSON::Any.new(fields)
    end
  end
end
