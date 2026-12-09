module Crig
  module Telemetry
    # The GenAI semantic-convention operation a span records
    # (upstream `telemetry::GenAiOperation`, #2390, #2724).
    #
    # Completion operations report the well-known `gen_ai.operation.name`
    # values of the OpenTelemetry GenAI semantic conventions. Streaming is a
    # delivery mode, not an operation: it is recorded as
    # `gen_ai.request.stream` (see `SpanBuilder#streaming`).
    enum GenAiOperation
      # A chat completion (`chat`), unary or streamed.
      Chat
      # A streaming chat completion. Deprecated upstream in favour of `Chat`;
      # it names `chat` and implies `gen_ai.request.stream = true`.
      ChatStreaming
      # A Gemini generate-content request (`generate_content`), unary or
      # streamed.
      GenerateContent
      # A Gemini Interactions API request (`chat`). Deprecated upstream in
      # favour of `Chat`; it names `chat`.
      Interactions
      # A streaming Gemini Interactions API request. Deprecated upstream in
      # favour of `Chat`; it names `chat` and implies
      # `gen_ai.request.stream = true`.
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

      # The operation's semantic-convention name. Every chat-shaped variant
      # answers `chat`: a stream is the same operation delivered differently.
      def as_str : String
        case self
        in .chat?, .chat_streaming?, .interactions?, .interactions_streaming?
          "chat"
        in .generate_content? then "generate_content"
        in .embeddings?       then "embeddings"
        in .rerank?           then "rerank"
        in .transcription?    then "transcription"
        in .image_generation? then "image_generation"
        in .audio_generation? then "audio_generation"
        end
      end

      # The delivery mode a deprecated streaming variant implies, or nil when
      # the operation states none (upstream's private `implied_streaming`).
      # Crystal cannot restrict a method to one type from another type's body,
      # so `SpanBuilder#initialize` reads it here.
      def implied_streaming : Bool?
        chat_streaming? || interactions_streaming? ? true : nil
      end

      # Whether the operation is a completion.
      def completion? : Bool
        chat? || chat_streaming? || generate_content? || interactions? || interactions_streaming?
      end
    end
  end
end
