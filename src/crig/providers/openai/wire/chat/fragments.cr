module Crig::Providers::OpenAI::Wire::Chat
  # The pin's dto::merge_fields for the native object assembled from fragments.
  module Fragments
    FRAGMENT_KEYS = %w[content input refusal reasoning reasoning_content reasoning_text thinking tool_plan transcript data arguments text summary]

    def self.merge(target : Hash(String, JSON::Any), delta : Hash(String, JSON::Any)) : Nil
      delta.each { |key, more| target[key] = merge_value(key, target[key]?, more) }
    end

    private def self.merge_value(key : String, existing : JSON::Any?, more : JSON::Any) : JSON::Any
      return more unless existing
      return existing if more.raw.nil?
      if %w[content thinking].includes?(key) && (existing.as_a? || more.as_a?)
        return content(existing, more)
      end
      if (text = existing.as_s?) && (fragment = more.as_s?)
        return strings(key, text, fragment)
      end
      merge_container(existing, more)
    end

    private def self.strings(key : String, text : String, more : String) : JSON::Any
      if FRAGMENT_KEYS.includes?(key)
        text = "" if text.strip == "null" && !more.strip.empty?
        JSON::Any.new(text + more)
      else
        JSON::Any.new(more.empty? && !text.empty? ? text : more)
      end
    end

    private def self.merge_container(existing : JSON::Any, more : JSON::Any) : JSON::Any
      if (list = existing.as_a?) && (items = more.as_a?)
        JSON::Any.new(list + items)
      elsif (object = existing.as_h?) && (fields = more.as_h?)
        merge(object, fields)
        existing
      elsif !existing.raw.nil? && !same_kind?(existing, more)
        existing
      else
        more
      end
    end

    private def self.same_kind?(left : JSON::Any, right : JSON::Any) : Bool
      # serde_json has one Number variant for both integer and float tokens.
      return true if left.raw.is_a?(Number) && right.raw.is_a?(Number)
      left.raw.class == right.raw.class
    end

    private def self.parts(value : JSON::Any) : Array(JSON::Any)
      return value.as_a if value.as_a?
      if text = value.as_s?
        return [JSON::Any.new({"type" => JSON::Any.new("text"), "text" => JSON::Any.new(text)})] unless text.empty?
      end
      [] of JSON::Any
    end

    private def self.content(existing : JSON::Any, more : JSON::Any) : JSON::Any
      merged = parts(existing).dup
      parts(more).each do |part|
        kind = NativeFields.str(part, "type")
        last = merged.last?
        if (kind == "text" || kind == "thinking") && last && NativeFields.str(last, "type") == kind && (fields = part.as_h?) && (previous = last.as_h?)
          merge(previous, fields)
        else
          merged << part
        end
      end
      JSON::Any.new(merged)
    end
  end
end
