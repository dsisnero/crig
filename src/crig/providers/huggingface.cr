module Crig
  module Providers
    module HuggingFace
    end
  end
end

require "./huggingface/client"
require "./huggingface/completion"
require "./huggingface/image_generation"
require "./huggingface/transcription"

module Crig
  module Providers
    module HuggingFace
      # The completion half; the media half is added in
      # `huggingface/client_media.cr`, where its models are defined first.
      struct Client
        include Crig::CompletionClient(Crig::Providers::HuggingFace::CompletionModel)
      end
    end
  end
end

require "./huggingface/client_media"
