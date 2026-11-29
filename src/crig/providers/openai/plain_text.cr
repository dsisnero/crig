module Crig
  module Providers
    module OpenAI
      module Chat
        # Flatten a content array of `type:"text"`/`type:"refusal"` parts into
        # one string, joining with `separator`. With `only_if_all_text`, a
        # content array holding any non-textual part is left as-is. Refusals
        # are textual content too (upstream #2613).
        # Native wire rewrites read only `text`; the default retains the public
        # typed helper's refusal-as-text compatibility contract.
        def self.flatten_text_content_parts(content : JSON::Any, separator : String, only_if_all_text : Bool, text_field_only : Bool = false) : JSON::Any
          parts = content.as_a? || return content
          texts = parts.map do |part|
            text_field_only ? part.as_h?.try(&.["text"]?).try(&.as_s?) : part_text(part)
          end
          return content if only_if_all_text && texts.any?(Nil)

          JSON::Any.new(texts.compact.join(separator))
        end

        private def self.part_text(part : JSON::Any) : String?
          object = part.as_h?
          return unless object

          object["text"]?.try(&.as_s?) || object["refusal"]?.try(&.as_s?)
        end

        # Remove tool messages, assistant tool calls and reasoning, and empty
        # assistant turns. Optionally strip names and flatten content; with
        # `merge_same_role`, join adjacent user or assistant text messages of
        # the same role with newlines (upstream #2613).
        def self.sanitize_plain_text_history(
          messages : Array(JSON::Any),
          flatten : Tuple(String, Bool)?,
          strip_names : Bool,
          merge_same_role : Bool,
        ) : Array(JSON::Any)
          kept = [] of JSON::Any
          messages.each do |message|
            object = message.as_h?
            unless object
              kept << message
              next
            end
            next if object["role"]?.try(&.as_s?) == "tool"

            updated = object.dup
            role = updated["role"]?.try(&.as_s?)
            if role == "assistant"
              updated.delete("tool_calls")
              updated.delete("reasoning_content")
            end
            updated.delete("name") if strip_names
            if (flat = flatten) && updated.has_key?("content")
              updated["content"] = flatten_text_content_parts(updated["content"], flat[0], flat[1])
            end
            next if role == "assistant" && empty_assistant_content?(updated["content"]?)

            kept << JSON::Any.new(updated)
          end

          return kept unless merge_same_role

          merge_adjacent_same_role(kept)
        end

        private def self.empty_assistant_content?(content : JSON::Any?) : Bool
          return true unless reported = content
          return true if reported.raw.nil?

          text = reported.as_s?
          !text.nil? && text.empty?
        end

        private def self.merge_adjacent_same_role(messages : Array(JSON::Any)) : Array(JSON::Any)
          merged = [] of JSON::Any
          messages.each do |message|
            previous = merged.last?
            combined = previous ? merged_same_role_text(previous, message) : nil
            if combined && (previous_object = previous.try(&.as_h?))
              updated = previous_object.dup
              updated["content"] = JSON::Any.new(combined)
              merged[merged.size - 1] = JSON::Any.new(updated)
            else
              merged << message
            end
          end
          merged
        end

        private def self.merged_same_role_text(previous : JSON::Any, message : JSON::Any) : String?
          previous_object = previous.as_h?
          object = message.as_h?
          return unless previous_object && object

          role = object["role"]?.try(&.as_s?)
          return unless role == "assistant" || role == "user"
          return unless previous_object["role"]?.try(&.as_s?) == role

          previous_text = previous_object["content"]?.try(&.as_s?)
          text = object["content"]?.try(&.as_s?)
          return unless previous_text && text

          "#{previous_text}\n#{text}"
        end
      end
    end
  end
end
