module Crig::Providers::Anthropic::Wire
  class MessagesDecoder
    private def start(index : UInt64, item : JSON::Any, writer : Writer) : Nil
      @started << index
      kind = N.str(item, "type") || ""
      if kind == "fallback"
        raise Crig::ProviderError.response("Anthropic performed an unsupported mid-output model fallback") if @opened
        @open[index] = {"opaque", ""}
        writer.open(index, Block.opaque(false), item)
        return
      end
      @opened = true
      if kind == "tool_use"
        start_call(index, item, writer)
        return
      end
      block = case kind
              when "text"              then Block.text
              when "thinking"          then Block.reasoning
              when "redacted_thinking" then Block.reasoning(true)
              else
                kind = "opaque"
                Block.opaque(true)
              end
      @open[index] = {kind, ""}
      writer.open(index, block, item)
      if kind == "text"
        N.array(item, "citations").each { |raw| MessagesCitations.of(raw).try { |citation| writer.cite(index, citation) } }
      end
      text = kind == "text" ? N.str(item, "text") : kind == "thinking" ? N.str(item, "thinking") : nil
      writer.push(index, text || "")
    end

    private def start_call(index : UInt64, item : JSON::Any, writer : Writer) : Nil
      @open[index] = {"tool_use", ""}
      id = N.str(item, "id") || ""
      name = N.str(item, "name") || ""
      if !name.empty?
        writer.open(index, Block.call(Crig::Completion::CallId.from_wire(id), name), item)
      else
        writer.fragment(index, Crig::Operation::CallFragment.new(id: id))
      end
      writer.announce(index, N.value(item, "input") || JSON::Any.new(nil))
    end

    private def delta(index : UInt64, delta : JSON::Any, writer : Writer) : Nil
      kind = N.str(delta, "type") || ""
      open_missing(index, kind, writer)
      case kind
      when "text_delta"     then writer.push(index, fragment(delta, "text"))
      when "thinking_delta" then writer.push(index, fragment(delta, "thinking"))
      when "input_json_delta"
        input_delta(index, fragment(delta, "partial_json"), writer)
        return
      when "citations_delta"
        citation = N.value(delta, "citation") || JSON::Any.new(nil)
        writer.edit(index) do |item|
          if fields = item.as_h?
            citations = N.array(item, "citations").dup
            citations << citation
            fields["citations"] = JSON::Any.new(citations)
          end
          item
        end
        MessagesCitations.of(citation).try { |cited| writer.cite(index, cited) }
        return
      end
      writer.edit(index) { |item| Crig::Operation::Completion.merge(item, delta.as_h) }
    end

    private def open_missing(index : UInt64, kind : String, writer : Writer) : Nil
      return if @started.includes?(index)
      case kind
      when "text_delta"     then start(index, JSON.parse(%({"type":"text","text":""})), writer)
      when "thinking_delta" then start(index, JSON.parse(%({"type":"thinking","thinking":""})), writer)
      end
    end

    private def input_delta(index : UInt64, text : String, writer : Writer) : Nil
      pending = @open[index]?
      unless pending && {"tool_use", "opaque"}.includes?(pending[0])
        raise Crig::ProviderError.response("Anthropic streamed input to content block #{index}, which takes none")
      end
      @open[index] = {pending[0], pending[1] + text}
      writer.push(index, text) if pending[0] == "tool_use"
    end

    private def fragment(delta : JSON::Any, key : String) : String
      N.str(delta, key) || raise Crig::ProviderError.response("Anthropic `#{N.str(delta, "type")}` carries no string `#{key}`")
    end

    private def stop(index : UInt64, writer : Writer) : Nil
      pending = @open.delete(index)
      return writer.finish(index) unless pending
      kind, json = pending
      complete = true
      writer.edit(index) do |item|
        replacement, complete = settled(item, kind, json)
        replacement
      end
      complete ? writer.finish(index) : writer.close(index)
    end

    private def settled(item : JSON::Any, kind : String, json : String) : {JSON::Any, Bool}
      case kind
      when "text"              then return {(N.str(item, "text") || "").strip.empty? ? JSON::Any.new(nil) : item, true}
      when "thinking"          then return {@unsigned_thinking || !N.str(item, "signature").to_s.empty? ? item : JSON::Any.new(nil), true}
      when "redacted_thinking" then return {!N.str(item, "data").to_s.empty? ? item : JSON::Any.new(nil), true}
      end
      settled_input(item, kind, json)
    end

    private def settled_input(item : JSON::Any, kind : String, json : String) : {JSON::Any, Bool}
      input = json.empty? ? N.value(item, "input") : Crig::JSONUtils.parse_tool_arguments(json)
      return {item, true} if kind == "opaque" && input.nil?
      if kind == "tool_use" && (input.nil? || input.raw.nil?)
        input = JSON.parse("{}")
      end
      if input && input.as_h?
        {Crig::Operation::Completion.merge(item, {"input" => input}), true}
      else
        kind == "tool_use" ? {JSON::Any.new(nil), true} : {item, false}
      end
    rescue JSON::ParseException
      kind == "tool_use" ? {JSON::Any.new(nil), true} : {item, false}
    end
  end
end
