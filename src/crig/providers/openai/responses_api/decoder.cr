require "./responses_citations"
require "json"
require "./event"
require "./classifier"
require "./responses_native"
require "./responses_slot"
require "../../../wire/decoder"
require "../../../wire/out"
require "../../../operation/completion"

module Crig::Providers::OpenAI
  # The indexed completion writer filled by Responses decoding.
  alias ResponsesWriter = Crig::Wire::Out(Crig::Operation::Completion, Crig::Streaming::StreamEvent, Crig::Operation::Finish, Crig::Operation::Turn)

  # One raw Responses state machine for unary and streamed replies, pinned to
  # responses_api/streaming.rs. Completed provider items own their native value;
  # incomplete ones retain canonical fields, and reasoning waits for its partner.
  class ResponsesDecoder < Crig::Wire::Decoder(Crig::Operation::Completion, ResponsesEvent, Crig::HttpClient::WireFrame, ResponsesWriter)
    alias N = ResponsesNative
    alias Slot = ResponsesSlot
    alias Block = Crig::Operation::Block
    alias Fragment = Crig::Operation::CallFragment
    CLIENT_EXECUTED = %w[computer_call local_shell_call shell_call apply_patch_call mcp_approval_request]

    @slots = [] of Slot
    @indexed = {} of UInt64 => Int32
    @current : Int32? = nil
    @held = [] of UInt64

    def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(ResponsesEvent)
      ResponsesClassifier.classify(frame.as_str)
    end

    def decode(event : ResponsesEvent, writer : ResponsesWriter) : Crig::Wire::Flow
      writer.order_by_index
      case event.kind
      in .frame?
        frame = event.frame || raise Crig::ProviderError.response("missing Responses frame")
        case kind = N.str(frame, "type")
        when "response.completed", "response.incomplete"
          response = N.value(frame, "response").try { |body| body.as_h?.try(&.dup) } || {} of String => JSON::Any
          response["status"] = JSON::Any.new("incomplete") if kind == "response.incomplete"
          finish(JSON::Any.new(response), writer)
        when "response.failed"
          raise Crig::ProviderError.from_provider_body(event.raw || "")
        else
          item_event(kind || "", frame, writer)
          Crig::Wire::Flow::More
        end
      in .whole?
        body = event.response || raise Crig::ProviderError.response("missing Responses body")
        finish(body, writer)
      in .failure?
        raise Crig::ProviderError.from_provider_body(event.raw || "")
      in .sentinel?
        Crig::Wire::Flow::More
      end
    end

    private def addressed(frame : JSON::Any, kind : Slot::Kind) : Int32?
      index = N.index(frame)
      if index && (slot = @indexed[index]?)
        return slot
      end
      id = N.value(frame, "item").try { |item| N.id(item) } || N.str(frame, "item_id")
      if id && !id.empty? && (slot = @slots.rindex { |known| known.id == id })
        return slot
      end
      @current.try do |current|
        slot = @slots[current]
        current if (index.nil? || !@indexed.has_value?(current)) && slot.open? && slot.kind == kind
      end
    end

    private def added(index : UInt64?, item : JSON::Any, writer : ResponsesWriter) : Int32
      if index && (previous = @indexed[index]?)
        vacate(previous, writer)
      end
      at = index && !@slots.any? { |slot| slot.at == index } ? index : writer.fresh_index
      kind = Slot.kind_of(item)
      case kind
      in .message?   then writer.open(at, Block.text, JSON::Any.new(nil))
      in .reasoning? then writer.open(at, Block.reasoning, JSON::Any.new(nil))
      in .call?      then writer.fragment(at, Fragment.new(id: N.str(item, "call_id"), name: N.str(item, "name")))
      in .opaque?
        type = N.str(item, "type")
        writer.open(at, Block.opaque(!type.nil? && !CLIENT_EXECUTED.includes?(type)), item)
      end
      slot = Slot.new(at, item)
      @slots << slot
      number = @slots.size - 1
      @indexed[index] = number if index
      @current = number
      slot.send(writer) if kind.call?
      number
    end

    private def vacate(number : Int32, writer : ResponsesWriter) : Nil
      slot = @slots[number]
      return unless slot.open?
      slot.open = false
      slot.flush(writer) if slot.kind.call?
      writer.close(slot.at)
      release(false, writer)
    end

    private def release(complete : Bool, writer : ResponsesWriter) : Nil
      held = @held
      @held = [] of UInt64
      held.each { |index| complete ? writer.finish(index) : writer.close(index) }
    end

    private def text(frame : JSON::Any, field : String, part_key : String, writer : ResponsesWriter) : Nil
      delta = N.str(frame, "delta") || ""
      return if delta.empty?
      kind = field == "message" ? Slot::Kind::Message : Slot::Kind::Reasoning
      slot = text_slot(frame, kind, writer)
      return unless slot
      return if slot.field && slot.field != field
      part = N.index(frame, part_key) || 0_u64
      if slot.part != part && !kind.message? && !slot.text.empty?
        slot.text += "\n\n"
        writer.push(slot.at, "\n\n")
      end
      slot.field = field
      slot.part = part
      slot.text += delta
      writer.push(slot.at, delta)
    end

    private def text_slot(frame : JSON::Any, kind : Slot::Kind, writer : ResponsesWriter) : Slot?
      if known = addressed(frame, kind)
        slot = @slots[known]
        return if !slot.open? && slot.kind == kind
        return slot if slot.open? && slot.kind == kind
      end
      item = JSON::Any.new({"type" => JSON::Any.new(kind.message? ? "message" : "reasoning")})
      @slots[added(N.index(frame), item, writer)]
    end

    private def arguments(frame : JSON::Any, writer : ResponsesWriter) : Nil
      if number = addressed(frame, Slot::Kind::Call)
        slot = @slots[number]
        if slot.open? && slot.kind.call?
          slot.arguments += N.str(frame, "delta") || ""
          slot.send(writer)
        end
      end
    end

    private def done(number : Int32, item : JSON::Any, writer : ResponsesWriter) : Nil
      slot = @slots[number]
      slot.open = false
      slot.id ||= N.id(item)
      nameless = false
      case slot.kind
      in .call?
        nameless = !slot.titled? && (N.str(item, "name") || "").empty?
        arguments = N.arguments(item) || slot.streamed_arguments
        rest = slot.remainder(arguments, writer)
        writer.fragment(slot.at, Fragment.new(id: slot.named? ? nil : N.str(item, "call_id"), name: N.str(item, "name"), arguments: rest))
      in .message?, .reasoning?
        item = done_text(slot, item, writer)
      in .opaque?
      end
      writer.edit(slot.at) { |_| item }
      if slot.kind.reasoning?
        @held << slot.at
      else
        writer.finish(slot.at)
        release(!nameless, writer)
      end
    end

    private def done_text(slot : Slot, item : JSON::Any, writer : ResponsesWriter) : JSON::Any
      text = N.text(item)
      if text.empty?
        if !slot.text.empty? && slot.field != "reasoning"
          item = N.stating(item, slot.kind, slot.text)
        end
      elsif text.starts_with?(slot.text)
        writer.push(slot.at, text.byte_slice(slot.text.bytesize, text.bytesize - slot.text.bytesize))
      else
        writer.restate(slot.at, text)
      end
      citations = N.citations(item)
      writer.set_citations(slot.at, citations) if slot.kind.message? && !citations.empty?
      item
    end

    private def item_event(kind : String, frame : JSON::Any, writer : ResponsesWriter) : Nil
      case kind
      when "response.output_item.added", "response.output_item.done"
        item = N.value(frame, "item")
        return unless item && item.as_h?
        index = N.index(frame)
        if kind == "response.output_item.added"
          added(index, item, writer)
        else
          done_event(index, item, frame, writer)
        end
      when "response.output_text.delta", "response.refusal.delta" then text(frame, "message", "content_index", writer)
      when "response.reasoning_summary_text.delta"                then text(frame, "summary", "summary_index", writer)
      when "response.reasoning_text.delta"                        then text(frame, "reasoning", "content_index", writer)
      when "response.function_call_arguments.delta", "response.custom_tool_call_input.delta"
        arguments(frame, writer)
      end
    end

    private def done_event(index : UInt64?, item : JSON::Any, frame : JSON::Any, writer : ResponsesWriter) : Nil
      known = addressed(frame, Slot.kind_of(item))
      if known
        slot = @slots[known]
        same = N.id(item) && slot.id == N.id(item)
        restates = slot.kind == Slot.kind_of(item) && (index || N.id(item).nil? || slot.id.nil? || N.id(item) == slot.id)
        return if !slot.open? && same
        known = nil unless slot.open? && restates
      end
      done(known || added(index, item, writer), item, writer)
    end

    private def restated(index : UInt64, item : JSON::Any, output : Array(JSON::Any), taken : Set(Int32)) : Int32?
      id = N.id(item)
      kind = Slot.kind_of(item)
      free = ->(number : Int32) { !taken.includes?(number) && @slots[number].kind == kind }
      if id && (number = @slots.each_index.find { |candidate| free.call(candidate) && @slots[candidate].id == id })
        return number
      end
      if (number = @indexed[index]?) && free.call(number)
        return number
      end
      @slots.each_index.find { |candidate| free.call(candidate) && !@indexed.has_value?(candidate) && (id.nil? || @slots[candidate].id.nil?) } || shifted(item, output, free)
    end

    private def shifted(item : JSON::Any, output : Array(JSON::Any), free : Int32 -> Bool) : Int32?
      @slots.each_index.find do |position|
        slot = @slots[position]
        free.call(position) && (N.id(item).nil? || slot.id.nil?) && @indexed.any? do |index, number|
          other = index < output.size ? output[index.to_i] : nil
          number == position && (other.nil? || Slot.kind_of(other) != slot.kind)
        end
      end
    end

    private def finish(response : JSON::Any, writer : ResponsesWriter) : Crig::Wire::Flow
      output = N.array(response, "output")
      if @slots.empty? && !output.any? { |item| Slot.kind_of(item).reasoning? }
        if reasoning = N.str(response, "reasoning").presence
          writer.whole(0_u64, Block.reasoning, JSON::Any.new(nil), reasoning)
        end
      end
      taken = Set(Int32).new
      output.each_with_index do |item, index|
        next unless item.as_h?
        number = restated(index.to_u64, item, output, taken)
        if number && !@slots[number].open?
          taken << number
          backfill(@slots[number], item, writer)
          next
        end
        number ||= added(@indexed.has_key?(index.to_u64) ? nil : index.to_u64, item, writer)
        taken << number
        done(number, item, writer)
      end
      release(!@slots.any?(&.open?), writer)
      @slots.each { |slot| slot.flush(writer) if slot.open? && slot.kind.call? }
      writer.end(N.finish(response))
    end

    private def backfill(slot : Slot, item : JSON::Any, writer : ResponsesWriter) : Nil
      ciphertext = N.value(item, "encrypted_content")
      return unless slot.kind.reasoning? && ciphertext && ciphertext.as_s?.presence
      writer.edit(slot.at) do |native|
        if N.str(native, "encrypted_content").presence.nil? && (fields = native.as_h?)
          fields["encrypted_content"] = ciphertext
        end
        native
      end
    end
  end
end
