require "./native_fields"

module Crig::Providers::OpenAI::Wire::Chat
  # Whole-block sources and reported USD costs (pinned chat/reported.rs).
  module Reported
    alias C = Crig::Completion
    alias N = NativeFields
    REPLY_FIELDS = %w[citations search_results web_search venice_parameters cost]

    private def self.url_source(url : String, title : String? = nil, quoted : String? = nil) : C::Source
      source = C::Source.new(C::SourceLocation.url(url))
      source = source.title(title) if title && !title.empty?
      source = source.cited_text(quoted) if quoted && !quoted.empty?
      source
    end

    def self.annotation_source(entry : JSON::Any) : Crig::Wire::WireCitation?
      return unless N.str(entry, "type") == "url_citation"
      cited = N.value(entry, "url_citation") || entry
      url = N.str(cited, "url").presence || return
      Crig::Wire::WireCitation.new(nil, [url_source(url, N.str(cited, "title"), N.str(cited, "content"))])
    end

    def self.reference(part : JSON::Any) : Crig::Wire::WireCitation?
      return unless N.str(part, "type") == "reference"
      sources = N.array(part, "reference_ids").map do |id|
        C::Source.new(C::SourceLocation.document(id: id.as_s? || id.to_json))
      end
      Crig::Wire::WireCitation.new(nil, sources) unless sources.empty?
    end

    def self.listed(fields : Hash(String, JSON::Any)) : Array(Crig::Wire::WireCitation)
      value = JSON::Any.new(fields)
      results = N.array(value, "search_results")
      sources = N.array(value, "citations").compact_map do |entry|
        url = entry.as_s? || next
        title = results.find { |result| N.str(result, "url") == url }.try { |result| N.str(result, "title") }
        url_source(url, title)
      end
      N.array(N.value(value, "venice_parameters"), "web_search_citations").each do |entry|
        if url = N.str(entry, "url")
          sources << url_source(url, N.str(entry, "title"), N.str(entry, "content"))
        end
      end
      N.array(value, "web_search").each do |entry|
        if url = N.str(entry, "link")
          sources << url_source(url, N.str(entry, "title"), N.str(entry, "content"))
        end
      end
      sources.reject { |source| source.location.url == "" }.map { |source| Crig::Wire::WireCitation.new(nil, [source]) }
    end

    private def self.number(value : JSON::Any?) : Float64?
      result = value.try { |entry| entry.as_f? || entry.as_i64?.try(&.to_f64) }
      result if result && result.finite?
    end

    private def self.usage_cost(cost : JSON::Any?) : C::Cost?
      return unless cost
      if cost.as_h?
        input = number(N.value(cost, "input_tokens_cost"))
        output = number(N.value(cost, "output_tokens_cost"))
        total = number(N.value(cost, "total_cost")) || (input && output ? input + output + (number(N.value(cost, "request_cost")) || 0.0) : nil)
        C::Cost.new(total: total, input: input, output: output) if total
      elsif total = number(cost)
        C::Cost.new(total: total)
      end
    end

    def self.cost(usage : JSON::Any?, fields : Hash(String, JSON::Any)) : C::Cost?
      if reported = usage_cost(N.value(usage, "cost"))
        return reported
      end
      if ticks = number(N.value(usage, "cost_in_usd_ticks"))
        return C::Cost.new(total: ticks / 1e10)
      end
      top = fields["cost"]?
      total = top.try(&.as_h?) ? number(N.value(top, "usd")) : number(top) || top.try(&.as_s?).try(&.strip.to_f64?)
      C::Cost.new(total: total) if total && total.finite?
    end
  end
end
