require "base64"

module Crig::Providers::Gemini
  struct Client
    include Crig::CompletionClient(Crig::Providers::Gemini::CompletionModel)
  end
end
