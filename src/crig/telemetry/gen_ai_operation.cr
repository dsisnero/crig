module Crig
  module Telemetry
    # The GenAI semantic-convention operation a span records
    # (upstream `telemetry::GenAiOperation`, #2390).
    enum GenAiOperation
      # A chat completion.
      Chat
      # A streaming chat completion.
      ChatStreaming
      # A Gemini generate-content request.
      GenerateContent
      # A Gemini Interactions API request.
      Interactions
      # A streaming Gemini Interactions API request.
      InteractionsStreaming
      # A text (or image) embedding request.
      Embeddings
      # A reranking request.
      Rerank
      # An audio transcription request.
      Transcription
      # An image generation request.
      ImageGeneration
      # An audio generation (text-to-speech) request.
      AudioGeneration

      # The operation's semantic-convention name.
      def as_str : String
        case self
        in .chat?                   then "chat"
        in .chat_streaming?         then "chat_streaming"
        in .generate_content?       then "generate_content"
        in .interactions?           then "interactions"
        in .interactions_streaming? then "interactions_streaming"
        in .embeddings?             then "embeddings"
        in .rerank?                 then "rerank"
        in .transcription?          then "transcription"
        in .image_generation?       then "image_generation"
        in .audio_generation?       then "audio_generation"
        end
      end

      # Whether the operation is a completion.
      def completion? : Bool
        chat? || chat_streaming? || generate_content? || interactions? || interactions_streaming?
      end
    end
  end
end
