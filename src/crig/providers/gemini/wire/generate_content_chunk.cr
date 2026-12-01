module Crig::Providers::Gemini::Wire
  # Classified REST fields; only consumed block shapes are strict.
  struct GenerateContentChunk
    getter fields : JSON::Any

    def initialize(@fields : JSON::Any)
    end
  end
end
