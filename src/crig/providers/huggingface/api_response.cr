module Crig
  module Providers
    module HuggingFace
      # The router's reply envelope: a chat or transcription reply carries its
      # payload, while a refusal arrives as `{"error": …}`. The chat half no
      # longer parses through it — the wire decoder owns that — so this is the
      # transcription half's reader.
      struct ApiResponse(T)
        getter ok : T?
        getter error : JSON::Any?

        def initialize(@ok : T? = nil, @error : JSON::Any? = nil)
        end

        def self.from_json_value(value : JSON::Any, & : JSON::Any -> T) : self
          if value.raw.is_a?(Hash) && !value.as_h["choices"]?
            new(error: value)
          else
            new(ok: yield value)
          end
        end
      end
    end
  end
end
