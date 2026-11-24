require "./extension_options"
require "./reply_extras"

module Crig
  module Completion
    module Options
      # A provider's marker (upstream `ProviderExtension`, v0.44 #2750): its key
      # and the two types that hang off it. Upstream states the association with
      # associated types (`PROVIDER`, `Options`, `Extras`); Crystal has none, so
      # a provider states the same three names in its own `extension` module
      # (`PROVIDER`, `Options`, `Extras`), and the conformance walk in
      # `spec/crig/completion/provider_extension_spec.cr` reads them.
      #
      # The key is stable API from v0.44: requests store provider options under
      # it, and the model catalog files the provider's models under it, so a
      # provider's key is not renamed in a minor release.
      module ProviderExtension
      end
    end
  end
end
