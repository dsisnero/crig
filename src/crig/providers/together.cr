require "./together/client"
require "./together/completion"
require "./together/embedding"

module Crig
  module Providers
    module Together
      TOGETHER_AI_BASE_URL = "https://api.together.xyz"

      # The provider name its wire reports (upstream
      # `providers/together/mod.rs::PROVIDER_NAME`).
      PROVIDER_NAME = "together"
    end
  end
end
