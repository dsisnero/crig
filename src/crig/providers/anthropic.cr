require "./anthropic/wire/dialects"
require "./anthropic/wire/messages"
require "./anthropic/wire/messages_document"
require "./anthropic/wire/models"
require "./anthropic/config"
require "./anthropic/client"
require "./anthropic/completion"
require "./anthropic/streaming"
require "./anthropic/model_listing"
require "./anthropic/verify_wire"

module Crig
  module Providers
    module Anthropic
      # The service that issues Anthropic reasoning (upstream #2580): the
      # dialect name a decoded reasoning part is sealed to, and the only issuer
      # a request here replays.
      ISSUER = "anthropic"
    end
  end
end
