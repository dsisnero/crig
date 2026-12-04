require "json"
require "../../../wire/decoder"
require "../../../wire/out"
require "../../../operation/completion"
require "./open_step"
require "./interactions_fields"
require "./interactions_citations"
require "./interactions_frame"

module Crig::Providers::Gemini::Interactions
  alias Writer = Crig::Wire::Out(Crig::Operation::Completion, Crig::Streaming::StreamEvent, Crig::Operation::Finish, Crig::Operation::Turn)

  # Pinned raw indexed reader: completed steps alone supply replayable items.
  class InteractionsDecoder < Crig::Wire::Decoder(Crig::Operation::Completion, InteractionsEvent, Crig::HttpClient::WireFrame, Writer)
    alias N = Gemini::Wire::GenerateContentFields
    alias Block = Crig::Operation::Block
    @steps = {} of UInt64 => OpenStep
    @model : String? = nil
    @status : String? = nil

    def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(InteractionsEvent)
      InteractionsFrame.classify(frame.as_str)
    end

    def decode(event : InteractionsEvent, writer : Writer) : Crig::Wire::Flow
      fields = event.fields
      if event.kind.whole?
        N.array(fields, "steps").each_with_index do |step, index|
          start(index.to_u64, step, writer)
          stop(index.to_u64, writer)
        end
        return complete(fields, writer)
      end
      kind = N.str(fields, "event_type") || ""
      case kind
      when "step.start", "step.delta", "step.stop" then step_event(fields, kind, writer)
      when "interaction.created"
        interaction = N.value(fields, "interaction")
        @model = N.str(interaction, "model") || N.str(interaction, "agent")
        @status = N.str(interaction, "status")
      when "interaction.status_update" then @status = N.str(fields, "status") || @status
      when "interaction.completed"     then return complete(N.value(fields, "interaction") || JSON.parse("{}"), writer)
      when "error"                     then raise Crig::ProviderError.from_provider_body(fields.to_json)
      end
      Crig::Wire::Flow::More
    end

    private def step_event(fields : JSON::Any, kind : String, writer : Writer) : Nil
      case kind
      when "step.start"
        if step = N.value(fields, "step")
          raise malformed(kind, "step") unless step.as_h?
          start(index(fields, kind), step, writer)
        end
      when "step.delta"
        delta = N.value(fields, "delta")
        raise malformed(kind, "delta") unless delta && delta.as_h?
        delta(index(fields, kind), delta, writer)
      when "step.stop" then stop(index(fields, kind), writer)
      end
    end

    private def index(fields : JSON::Any, kind : String) : UInt64
      N.offset(fields, "index") || raise Crig::ProviderError.response("an Interactions `#{kind}` event names no step index")
    end

    private def malformed(kind : String, field : String) : Crig::ProviderError
      Crig::ProviderError.response("an Interactions `#{kind}` event carries no `#{field}` object")
    end

    private def start(index : UInt64, step : JSON::Any, writer : Writer) : Nil
      kind = N.str(step, "type") || ""
      open = OpenStep.new(kind, step.clone)
      case kind
      when "thought"
        writer.open(index, Block.reasoning, step)
        N.array(step, "summary").each do |summary|
          writer.push(index, N.str(summary, "text") || "") if N.str(summary, "type") == "text"
        end
      when "model_output"
        N.array(step, "content").each { |item| open.items << open_content(item.clone, writer) }
        open.step.as_h?.try { |fields| fields["content"] = JSON::Any.new([] of JSON::Any) }
      when "function_call"
        call_fields(index, step, writer)
        writer.edit(index) { step }
      else
        writer.open(index, Block.opaque(!%w[user_input function_result].includes?(kind)), step)
      end
      @steps[index] = open
    end

    private def call_fields(index : UInt64, step : JSON::Any, writer : Writer) : Nil
      writer.fragment(index, Crig::Operation::CallFragment.new(id: N.str(step, "id"), name: N.str(step, "name")))
      if arguments = N.value(step, "arguments")
        writer.announce(index, arguments)
      end
    end

    private def open_content(content : JSON::Any, writer : Writer) : {UInt64, JSON::Any}
      index = writer.fresh_index
      kind = N.str(content, "type")
      image = kind == "image" ? image(content) : nil
      block = kind == "text" ? Block.text : image ? Block.image(image) : Block.opaque(true)
      writer.open(index, block, JSON::Any.new(nil))
      writer.push(index, N.str(content, "text") || "") if kind == "text"
      {index, content}
    end

    private def image(content : JSON::Any) : Crig::Completion::Image?
      source = if data = N.str(content, "data")
                 Crig::Completion::DocumentSourceKind.base64(data)
               elsif uri = N.str(content, "uri")
                 Crig::Completion::DocumentSourceKind.url(uri)
               else
                 return
               end
      mime = N.str(content, "mime_type").try { |type| Crig::Completion::MimeType.image_from_mime_type(type) }
      Crig::Completion::Image.new(source, mime)
    end

    private def delta(index : UInt64, delta : JSON::Any, writer : Writer) : Nil
      kind = N.str(delta, "type") || ""
      open_missing(index, kind, writer)
      open = @steps[index]
      case open.kind
      when "model_output"  then output_delta(open, delta, kind, writer)
      when "thought"       then thought_delta(index, delta, kind, writer)
      when "function_call" then call_delta(index, delta, kind, open, writer)
      else
        edit(index, delta, writer)
      end
    end

    private def open_missing(index : UInt64, kind : String, writer : Writer) : Nil
      unless @steps.has_key?(index)
        implied = case kind
                  when "text", "text_annotation_delta", "image", "audio", "document", "video" then "model_output"
                  when "thought_summary", "thought_signature"                                 then "thought"
                  when "arguments_delta"                                                      then "function_call"
                  else                                                                             kind
                  end
        start(index, JSON.parse({"type" => implied}.to_json), writer)
      end
    end

    private def thought_delta(index : UInt64, delta : JSON::Any, kind : String, writer : Writer) : Nil
      return edit(index, delta, writer) unless kind == "thought_summary"
      content = N.value(delta, "content") || JSON::Any.new(nil)
      writer.push(index, N.str(content, "text") || "") if N.str(content, "type") == "text"
      writer.edit(index) { |item| Crig::Operation::Completion.merge(item, {"summary" => JSON::Any.new([content])}) }
    end

    private def call_delta(index : UInt64, delta : JSON::Any, kind : String, open : OpenStep, writer : Writer) : Nil
      if kind == "arguments_delta"
        value = N.value(delta, "arguments")
        fragment = value && !value.raw.nil? ? value.as_s? || value.to_json : ""
        open.arguments += fragment
        writer.fragment(index, Crig::Operation::CallFragment.new(arguments: fragment))
      else
        call_fields(index, delta, writer) if kind == "function_call"
        edit(index, delta, writer)
      end
    end

    private def edit(index : UInt64, delta : JSON::Any, writer : Writer) : Nil
      writer.edit(index) do |item|
        if N.value(item, "type") == N.value(delta, "type") && (fields = item.as_h?)
          JSON::Any.new(fields.merge(delta.as_h))
        else
          Crig::Operation::Completion.merge(item, delta.as_h)
        end
      end
    end

    private def output_delta(open : OpenStep, delta : JSON::Any, kind : String, writer : Writer) : Nil
      if (last = open.items.last?) && %w[text text_annotation_delta].includes?(kind) && N.str(last[1], "type") == "text"
        writer.push(last[0], N.str(delta, "text") || "") if kind == "text"
        fields = delta.as_h.dup
        fields.delete("type")
        open.items[open.items.size - 1] = {last[0], Crig::Operation::Completion.merge(last[1], fields)}
      else
        open.items << open_content(delta, writer)
      end
    end

    private def stop(index : UInt64, writer : Writer) : Nil
      open = @steps.delete(index) || return
      case open.kind
      when "function_call"
        unless open.arguments.empty?
          begin
            arguments = Crig::JSONUtils.parse_tool_arguments(open.arguments)
            writer.edit(index) { |item| item.as_h["arguments"] = arguments; item }
          rescue JSON::ParseException
            # The writer owns malformed-call settlement, as upstream does.
          end
        end
        writer.finish(index)
      when "model_output"
        if open.items.empty?
          block = writer.fresh_index
          writer.open(block, Block.text, open.step)
          writer.finish(block)
        else
          open.items.each do |block, item|
            N.array(item, "annotations").each { |entry| InteractionsCitations.of(entry).try { |citation| writer.cite(block, citation) } }
            step = open.step.clone
            step.as_h["content"] = JSON::Any.new([item])
            writer.edit(block) { step }
            writer.finish(block)
          end
        end
      else
        writer.finish(index)
      end
    end

    private def complete(interaction : JSON::Any, writer : Writer) : Crig::Wire::Flow
      model = N.str(interaction, "model") || N.str(interaction, "agent") || @model
      status = N.str(interaction, "status") || @status
      reason, error = InteractionsFields.ending(status, N.array(interaction, "errors"))
      writer.end(Crig::Operation::Finish.new(usage: InteractionsFields.usage(N.value(interaction, "usage")), reason: reason,
        response_id: N.str(interaction, "id"), model: model, error: error))
    end
  end
end
