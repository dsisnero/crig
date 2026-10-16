require "./anthropic/client"
require "./anthropic/completion"
require "./anthropic/streaming"
require "./anthropic/model_listing"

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
