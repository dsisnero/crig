module Crig
  module Providers
    module OpenAI
      module Chat
        # Flatten a content array of textual parts into one string, joining
        # with `separator` (upstream `chat.rs`'s `flatten`): a part contributes
        # its `text` field, and a part that is not textual contributes nothing.
        # With `only_if_all_text`, an array holding any non-textual part is left
        # as it is.
        def self.flatten_text_content_parts(
          content : JSON::Any,
          separator : String,
          only_if_all_text : Bool = false,
        ) : JSON::Any
          parts = content.as_a? || return content
          texts = parts.map { |part| part.as_h?.try(&.["text"]?).try(&.as_s?) }
          return content if only_if_all_text && texts.any?(Nil)

          JSON::Any.new(texts.compact.join(separator))
        end
      end
    end
  end
end
