require "json"
require "log"
require "../../../wire/decoder"
require "../../../wire/out"
require "../../../operation/completion"
require "../../internal/wire"
require "./generate_content_frame"
require "./generate_content_document"
require "./generate_content_chunk"
require "./generate_content_fields"
require "./generate_content_citations"

module Crig::Providers::Gemini::Wire
  alias Writer = Crig::Wire::Out(Crig::Operation::Completion, Crig::Streaming::StreamEvent, Crig::Operation::Finish, Crig::Operation::Turn)

  # Indexed native parts for both REST reply modes (pinned streaming.rs).
  class GenerateContentDecoder < Crig::Wire::Decoder(Crig::Operation::Completion, GenerateContentChunk, Crig::HttpClient::WireFrame, Writer)
    alias N = Crig::JSONUtils::Lenient
    alias Block = Crig::Operation::Block
    @finish : String? = nil
    @usage : Crig::Completion::Usage? = nil
    @model : String? = nil
    @response_id : String? = nil
    @open : {UInt64, Bool}? = nil
    @signed = false
    @last : UInt64? = nil
    @signature : String? = nil
    @answer = GenerateContentAnswer.new
    @placed = [] of {UInt64, UInt64}?
    @placement : {UInt64, UInt64}? = nil
    @grounding = [] of GenerateContentCitations::Citation
    @recitations = [] of GenerateContentCitations::Citation
    @chunks = 0

    def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(GenerateContentChunk)
      text = frame.as_str
      markers = GenerateContentFrame.analysis_only?(text) ? ["responseId"] : GenerateContentFrame::CHUNK_MARKERS
      Crig::Providers::Internal::Wire.classify_marker_keyed_frame(text, markers) do |json|
        fields = Crig::JSONUtils.parse_full_width(json)
        raise JSON::ParseException.new("GenerateContent chunk is not an object", 0, 0) unless fields.as_h?
        # The usage report is read from the frame's own tokens, so a count past
        # the signed range keeps its exact value; a frame that states none
        # leaves the earlier report in place (upstream keeps the last one).
        @usage = GenerateContentFields.usage_of(json) || @usage
        GenerateContentChunk.new(fields)
      end
    end

    def decode(event : GenerateContentChunk, writer : Writer) : Crig::Wire::Flow
      data = event.fields
      metadata(data)
      if (error = N.get(data, "error")) && !error.raw.nil?
        raise in_band_error(error)
      end
      if blocked = GenerateContentFields.blocked(N.get(data, "promptFeedback"))
        raise blocked
      end
      candidate = candidate(data) || return Crig::Wire::Flow::More
      reason = N.get(candidate, "finishReason")
      record_reason(reason)
      write_parts(candidate, writer)
      record_citations(candidate)
      finish = @finish.try { |name| GenerateContentFields.finish(name) }
      reason && finish && !finish.kind.stop? && !finish.kind.length? ? end_reply(writer) : Crig::Wire::Flow::More
    end

    private def record_reason(reason : JSON::Any?) : Nil
      if name = reason.try(&.as_s?)
        @finish = name
      elsif reason && (reason.as_i64? || reason.as_f?)
        @finish = "FINISH_REASON_#{reason}"
      end
    end

    private def write_parts(candidate : JSON::Any, writer : Writer) : Nil
      if parts = parts(candidate)
        @chunks += 1
        @placed.clear
        parts.each do |part|
          part(part, writer)
          @placed << @placement
          @placement = nil
        end
      end
    end

    private def record_citations(candidate : JSON::Any) : Nil
      if metadata = N.get(candidate, "groundingMetadata")
        @grounding = GenerateContentCitations.grounding(metadata, @placed, @answer, @chunks > 1)
      end
      if metadata = N.get(candidate, "citationMetadata")
        @recitations.concat(GenerateContentCitations.recitations(metadata, @answer))
      end
    end

    def eof(writer : Writer) : Crig::Wire::Flow
      end_reply(writer)
    end

    private def metadata(data : JSON::Any) : Nil
      if id = N.str(data, "responseId").presence
        @response_id = id
      end
      if model = N.str(data, "modelVersion").presence
        @model = model
      end
    end

    private def candidate(data : JSON::Any) : JSON::Any?
      candidates = N.get(data, "candidates")
      return if candidates.nil? || candidates.raw.nil?
      list = candidates.as_a? || raise malformed("candidates that are not a list")
      first = list.first? || return
      raise malformed("a candidate that is not an object") unless first.as_h?
      first
    end

    private def parts(candidate : JSON::Any) : Array(JSON::Any)?
      content = N.get(candidate, "content")
      return if content.nil? || content.raw.nil?
      raise malformed("candidate content that is not an object") unless content.as_h?
      parts = N.get(content, "parts")
      return if parts.nil? || parts.raw.nil?
      parts.as_a? || raise malformed("candidate parts that are not a list")
    end

    private def end_reply(writer : Writer) : Crig::Wire::Flow
      reason = @finish || raise Crig::ProviderError.truncated
      @finish = nil
      close(writer)
      (@grounding + @recitations).each { |index, citation| writer.cite(index, citation) }
      @grounding.clear
      @recitations.clear
      writer.end(Crig::Operation::Finish.new(usage: @usage || Crig::Completion::Usage.new, reason: GenerateContentFields.finish(reason), response_id: @response_id, model: @model))
    end

    private def close(writer : Writer) : Nil
      if opened = @open
        @open = nil
        writer.finish(opened[0])
      end
    end

    private def open(block : Block, item : JSON::Any, text : String, writer : Writer) : Nil
      close(writer)
      index = writer.fresh_index
      if signature = @signature
        @signature = nil
        if fields = item.as_h?
          fields["thoughtSignature"] ||= JSON::Any.new(signature)
        end
      end
      @last = index
      @signed = !N.str(item, "thoughtSignature").presence.nil?
      if block.kind.text?
        @answer.open(index, text)
        @placement = {index, 0_u64}
      end
      writer.open(index, block, item)
      writer.push(index, text)
      if block.kind.text? || block.kind.reasoning?
        @open = {index, block.kind.reasoning?}
      else
        writer.finish(index)
      end
    end

    private def part(part : JSON::Any, writer : Writer) : Nil
      fields = part.as_h?
      return open(Block.opaque(false), part, "", writer) unless fields
      thought = N.get(part, "thought").try(&.as_bool?) == true
      signature = N.str(part, "thoughtSignature").presence
      if text = N.str(part, "text")
        return if text.empty? && signature.nil?
        return text_part(part, text, thought, signature, writer)
      end
      if call = N.get(part, "functionCall").try(&.as_h?)
        return call_part(part, JSON::Any.new(call), writer)
      end
      if !thought && (image = image(part))
        return open(Block.image(image), part, "", writer)
      end
      data = fields.keys.any? { |key| !GenerateContentDocument::BARE_PART_KEYS.includes?(key) }
      return sign(signature, writer) if !data && signature
      open(Block.opaque(data), part, "", writer)
    end

    private def text_part(part : JSON::Any, text : String, thought : Bool, signature : String?, writer : Writer) : Nil
      if (opened = @open) && opened[1] == thought && !(@signed && signature)
        index = opened[0]
        @signed ||= !signature.nil?
        @placement = @answer.push(index, text).try { |position| {index, position} } unless thought
        writer.push(index, text)
        writer.edit(index) { |item| GenerateContentDocument.merge_part(item, part) }
      else
        open(thought ? Block.reasoning : Block.text, part, text, writer)
      end
    end

    private def call_part(part : JSON::Any, call : JSON::Any, writer : Writer) : Nil
      name = N.str(call, "name") || ""
      if name.empty?
        Log.warn { "Gemini sent a function call without a name; nothing can answer it" }
        return
      end
      id = N.str(call, "id") || ""
      args = N.get(call, "args").try(&.to_json) || "{}"
      open(Block.call(Crig::Completion::CallId.from_wire(id), name), part, args, writer)
    end

    private def image(part : JSON::Any) : Crig::Completion::Image?
      inline = N.get(part, "inlineData")
      mime = N.str(inline, "mimeType") || return
      data = N.str(inline, "data") || return
      type = Crig::Completion::MimeType.image_from_mime_type(mime) || return
      Crig::Completion::Image.base64(data, type)
    end

    private def sign(signature : String, writer : Writer) : Nil
      index = @open.try(&.[0]) || @last
      unless index
        @signature = signature
        return
      end
      writer.edit(index) do |item|
        item.as_h?.try { |fields| fields["thoughtSignature"] = JSON::Any.new(signature) }
        item
      end
    end

    private def in_band_error(error : JSON::Any) : Crig::ProviderError
      body = JSON::Any.new({"error" => error}).to_json
      status = GenerateContentFields.number(error, "code")
      if status && status >= 400 && status <= 599
        Crig::ProviderError.from_http_response(status.to_i, body)
      else
        Crig::ProviderError.from_provider_body(body)
      end
    end

    private def malformed(what : String) : Crig::ProviderError
      Crig::ProviderError.response("Gemini sent #{what}")
    end
  end
end
