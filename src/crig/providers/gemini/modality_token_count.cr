require "base64"

module Crig::Providers::Gemini
  struct ModalityTokenCount
    include JSON::Serializable

    @[JSON::Field(key: "modality")]
    getter modality : Modality
    @[JSON::Field(key: "tokenCount")]
    getter token_count : Int32 = 0

    def initialize(@modality : Modality, @token_count : Int32 = 0)
    end
  end
end
