module Crig::Providers::OpenAI::Wire::Chat
  class StreamDecoder
    private def call(call : JSON::Any, writer : Writer) : Nil
      close_writing(writer)
      id = call_id(call)
      args = N.at(call, "function", "arguments").try { |value| value.as_s? || value.to_json }
      name = (N.at(call, "function", "name") || N.at(call, "custom", "name")).try(&.as_s?)
      at = call_address(call, id, name, args, writer)
      open = @calls.find { |open| open.at == at }
      if open
        open.id = id if id
        open.arguments += args || ""
      else
        opaque = N.unknown_call?(call)
        writer.open(at, Block.opaque(false), JSON::Any.new(nil)) if opaque
        open = OpenCall.new(at, id, opaque, args || "")
        @calls << open
      end
      unless open.opaque?
        writer.fragment(at, Crig::Operation::CallFragment.new(id: id, name: name, arguments: args))
      end
      fields = call.as_h?.try(&.dup) || {} of String => JSON::Any
      fields.delete("index")
      writer.edit(at) do |item|
        target = item.as_h? || {} of String => JSON::Any
        Fragments.merge(target, fields)
        JSON::Any.new(target)
      end
    end

    private def call_id(call : JSON::Any) : String?
      raw = N.value(call, "id")
      if id = raw.try(&.as_s?)
        return id unless id.empty? || id == "null"
      end
      raw.try { |value| value.as_i64? || value.as_f? }.try(&.to_s)
    end

    private def call_address(call : JSON::Any, id : String?, name : String?, arguments : String?, writer : Writer) : UInt64
      if index = N.count(call, "index")
        return index.to_u64
      end
      starts = (name && !name.empty?) || (arguments && !arguments.empty?)
      held = if id
               @calls.find { |open| open.id == id }
             else
               @calls.last?.try { |open| open if open.opaque? || !open.complete? || !starts }
             end
      held.try(&.at) || writer.fresh_index
    end

    private def close_calls(writer : Writer, all : Bool) : Nil
      waiting = [] of OpenCall
      calls = @calls
      @calls = [] of OpenCall
      calls.each do |call|
        if call.opaque?
          writer.finish(call.at)
          next
        end
        input = nil.as(JSON::Any?)
        complete = false
        writer.edit(call.at) do |item|
          input = N.at(item, "custom", "input") || JSON::Any.new("") if N.custom?(item)
          complete = complete_call?(item, !input.nil?)
          item
        end
        unless all || complete
          waiting << call
          next
        end
        if value = input
          writer.announce(call.at, JSON::Any.new({"input" => value}))
        end
        if @finish.try(&.kind.length?) && !complete
          writer.close(call.at)
        else
          writer.finish(call.at)
        end
      end
      @calls = waiting
    end

    private def complete_call?(item : JSON::Any, custom : Bool) : Bool
      arguments = N.at(item, "function", "arguments")
      return custom unless arguments
      if text = arguments.as_s?
        !Crig::JSONUtils.parse_tool_arguments(text).as_h?.nil?
      else
        !arguments.as_h?.nil?
      end
    rescue JSON::ParseException
      false
    end
  end
end
