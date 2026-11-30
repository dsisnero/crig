require "json"
require "../../plain_text"

module Crig::Providers::OpenAI::Wire::Chat
  # Pinned `chat.rs::rewrite_body(Perplexity | Mira)`: join text arrays,
  # all arrays on Mira, only tagged text arrays on Perplexity. Roles, native
  # fields and other content shapes stay unchanged.
  module ContentArrayBody
    # Apply the content-only transformation to the final merged body.
    def self.apply(body : JSON::Any, *, all_parts : Bool = false) : JSON::Any
      map = body.as_h? || return body
      messages = map["messages"]?.try(&.as_a?) || return body
      messages.each do |message|
        fields = message.as_h? || next
        content = fields["content"]? || next
        parts = content.as_a? || next
        next unless all_parts || parts.all? { |part| part.as_h?.try(&.["type"]?).try(&.as_s?) == "text" }
        fields["content"] = Crig::Providers::OpenAI::Chat.flatten_text_content_parts(content, "\n", false, text_field_only: true)
      end
      body
    end
  end
end
