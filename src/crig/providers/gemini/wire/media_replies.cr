require "base64"
require "./generate_content_fields"
require "../../../completion/usage"
require "../../../image_generation"
require "../../../transcription"

module Crig::Providers::Gemini::Wire
  # A media reply as its wire stated it, and the usage report read from its own
  # tokens (the pinned `usage_of` reads a reply's `u64` counters strictly, so the
  # report is taken from the frame before the tree is read).
  struct MediaReply
    # The reply document, with an integer past the signed range kept as the
    # digits its wire stated (`JSONUtils.parse_full_width`).
    getter value : JSON::Any
    # The reply's own usage report; nothing reported reads as empty.
    getter usage : Crig::Completion::Usage

    def initialize(@value : JSON::Any, @usage : Crig::Completion::Usage = Crig::Completion::Usage.new)
    end
  end

  # The independent media replies (pinned
  # `providers/gemini/image_generation.rs::image_of` and
  # `providers/gemini/transcription.rs::transcript_of`): each reads the reply
  # document the provider sent, leniently, so a field the completion path models
  # does not fail it. They share the wire's frame marker classification with
  # `GenerateContent`, but not its typed body: a media reply has no decoded parts.
  module MediaReplies
    alias N = Crig::JSONUtils::Lenient

    # The markers a media reply's frame states about itself.
    MARKERS = ["candidates", "promptFeedback", "usageMetadata"]

    # `text` read as a media reply: its document and the usage report its own
    # tokens state. A frame that is not a JSON object is not a reply.
    def self.read(text : String) : MediaReply
      value = Crig::JSONUtils.parse_full_width(text)
      raise JSON::ParseException.new("Gemini media reply is not an object", 0, 0) unless value.as_h?

      MediaReply.new(value, GenerateContentFields.usage_of(text) || Crig::Completion::Usage.new)
    end

    # The first non-thought `inlineData` part whose MIME type is an image
    # (pinned `image_of`). A reply with no candidates (a blocked prompt) holds no
    # image and reports the same error.
    def self.image_of(reply : MediaReply) : Crig::ImageGenerationResponse
      value = reply.value
      data = nil.as(String?)
      N.arr(value, "candidates").each do |candidate|
        content = N.get(candidate, "content") || next
        N.arr(content, "parts").each do |part|
          next if N.get(part, "thought").try(&.as_bool?) == true

          inline = N.get(part, "inlineData") || next
          mime = N.str(inline, "mimeType") || next
          next unless mime.starts_with?("image/")

          data = N.str(inline, "data")
          break if data
        end
        break if data
      end

      image = decode_base64(data)
      Crig::ImageGenerationResponse.new(
        image,
        usage: reply.usage,
        model: N.str(value, "modelVersion"),
        response_id: N.str(value, "responseId") || "",
      )
    end

    # The first candidate's visible text, in order (pinned `transcript_of`): a
    # thought part is not transcript, and a reply with no text is an error.
    def self.transcript_of(reply : MediaReply) : Crig::TranscriptionResponse
      value = reply.value
      candidate = N.arr(value, "candidates").first? ||
                  raise Crig::ProviderError.response("No response candidates in response")

      parts = [] of String
      if content = N.get(candidate, "content")
        N.arr(content, "parts").each do |part|
          next if N.get(part, "thought").try(&.as_bool?) == true

          if text = N.str(part, "text")
            parts << text
          end
        end
      end
      if parts.empty?
        raise Crig::ProviderError.response("Response content contains no text")
      end

      Crig::TranscriptionResponse.new(
        parts.join,
        usage: reply.usage,
        model: N.str(value, "modelVersion"),
        response_id: N.str(value, "responseId") || "",
      )
    end

    private def self.decode_base64(data : String?) : Bytes
      raise Crig::ProviderError.response("Gemini image generation response did not include image data") unless data

      Base64.decode(data)
    rescue error : Base64::Error
      raise Crig::ProviderError.response("Gemini image data was not valid base64: #{error.message}")
    end
  end
end
