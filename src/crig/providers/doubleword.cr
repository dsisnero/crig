require "./doubleword/client"
require "./doubleword/completion"
require "./doubleword/embedding"

module Crig
  module Providers
    module Doubleword
      # The provider key (upstream `providers/doubleword.rs::PROVIDER_NAME`).
      PROVIDER_NAME = "doubleword"
    end
  end
end
