require "base64"

module Crig::Providers::Gemini::Interactions
  # Raw native steps are replayed verbatim; edited blocks retain only identity.
  class InteractionsSteps
    alias C = Crig::Completion
    alias Ids = Crig::Providers::Internal::WireIds

    def initialize(@target : InteractionsReplayTarget, @model : String)
    end

    def encode(history : Array(C::Message)) : Array(JSON::Any)
      ids = Ids.for_target(history, @target, @model)
      steps = [] of JSON::Any
      history.each do |message|
        if message.role.assistant?
          message.content.each do |block|
            step = assistant(block.as(C::AssistantContent), ids)
            steps << step if step
          end
        else
          user(message, steps, ids)
        end
      end
      steps
    end

    private def user(message : C::Message, steps : Array(JSON::Any), ids : Ids) : Nil
      run = [] of JSON::Any
      message.content.each do |part|
        part = part.as(C::UserContent)
        if result = part.tool_result
          flush(run, steps)
          steps << result(result, ids)
        else
          run << user_content(part)
        end
      end
      flush(run, steps)
    end

    private def flush(run : Array(JSON::Any), steps : Array(JSON::Any)) : Nil
      return if run.empty?
      steps << JSON.parse({"type" => "user_input", "content" => run}.to_json)
      run.clear
    end

    private def assistant(block : C::AssistantContent, ids : Ids) : JSON::Any?
      replay = block.replay(@target, ids)
      return replay.item if replay.kind.item?
      step = case block.kind
             in .text? then output(text(block.text.try(&.text) || ""))
             in .reasoning?
               reasoning = block.reasoning || return
               return if reasoning.redacted? || reasoning.text.strip.empty?
               JSON.parse({"type" => "thought", "summary" => [text(reasoning.text)]}.to_json)
             in .tool_call?
               call = block.tool_call || return
               JSON.parse({"type" => "function_call", "name" => call.function.name.to_s, "arguments" => call.function.arguments_value, "id" => ids.spell(call.id)}.to_json)
             in .image?  then output(media("image", block.image || raise C::MessageError.new("Missing image")))
             in .opaque? then return block.opaque.try(&.item)
             end
      if identity = replay.identity
        step.as_h.merge!(identity)
        if call = block.tool_call
          step.as_h["id"] = JSON::Any.new(ids.spell(call.id))
        end
      end
      step
    end

    private def output(content : JSON::Any) : JSON::Any
      JSON.parse({"type" => "model_output", "content" => [content]}.to_json)
    end

    private def text(value : String) : JSON::Any
      JSON.parse({"type" => "text", "text" => value}.to_json)
    end

    private def user_content(part : C::UserContent) : JSON::Any
      case part.kind
      in .text?  then text(part.text.try(&.text) || "")
      in .image? then media("image", part.image || raise C::MessageError.new("Missing image"))
      in .audio? then media("audio", part.audio || raise C::MessageError.new("Missing audio"))
      in .video? then media("video", part.video || raise C::MessageError.new("Missing video"))
      in .document?
        document = part.document || raise C::MessageError.new("Missing document")
        if document.media_type && document.media_type != C::DocumentMediaType::PDF && document.data.kind.string?
          text(document.data.string_value || "")
        else
          media("document", document)
        end
      in .tool_result? then raise Crig::EncodeError.request("a tool result is a step of its own")
      end
    end

    def media(kind : String, value : C::Image | C::Audio | C::Video | C::Document) : JSON::Any
      mime = case value
             in C::Image    then value.media_type.try { |type| C::MimeType.image_to_mime_type(type) }
             in C::Audio    then value.media_type.try { |type| C::MimeType.audio_to_mime_type(type) }
             in C::Video    then value.media_type.try { |type| C::MimeType.video_to_mime_type(type) }
             in C::Document then value.media_type.try { |type| C::MimeType.document_to_mime_type(type) }
             end
      source = value.data
      unless mime && (source.kind.url? || source.kind.base64? || source.kind.string?)
        raise Crig::EncodeError.request("Gemini Interactions cannot receive this #{kind} in its form")
      end
      data = source.string_value || ""
      data = Base64.strict_encode(data) if source.kind.string?
      JSON::Any.new({"type" => JSON::Any.new(kind), "mime_type" => JSON::Any.new(mime), (source.kind.url? ? "uri" : "data") => JSON::Any.new(data)})
    end

    private def result(result : C::ToolResult, ids : Ids) : JSON::Any
      values = result.content.to_a
      value = if values.size == 1 && (single = values.first) && single.kind.text?
                JSON::Any.new(single.text.try(&.text) || "")
              elsif values.size == 1 && values.first.kind.json?
                json = values.first.json_value || JSON::Any.new(nil)
                json.as_s? || json.as_h? ? json : JSON::Any.new({"result" => json})
              else
                JSON::Any.new(values.map { |entry| result_content(entry) })
              end
      fields = {"type" => JSON::Any.new("function_result"), "name" => JSON::Any.new(result.name.to_s), "call_id" => JSON::Any.new(ids.spell(result.call)), "result" => value}
      fields["is_error"] = JSON::Any.new(true) if result.error?
      JSON::Any.new(fields)
    end

    private def result_content(entry : C::ToolResultContent) : JSON::Any
      case entry.kind
      in .text?  then text(entry.text.try(&.text) || "")
      in .json?  then text((entry.json_value || JSON::Any.new(nil)).to_json)
      in .image? then media("image", entry.image || raise C::MessageError.new("Missing image"))
      end
    end
  end
end
