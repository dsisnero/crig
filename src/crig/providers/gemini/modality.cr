require "base64"

module Crig::Providers::Gemini
  enum Modality
    MODALITY_UNSPECIFIED
    TEXT
    IMAGE
    VIDEO
    AUDIO
    DOCUMENT
  end
end
