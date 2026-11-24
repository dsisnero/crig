require "../completion/usage"

module Crig
  module Operation
    # A completion reply's cost (upstream `operation/completion.rs`'s `priced`
    # and `catalog_cost`, v0.44): the one the provider reported, else the
    # counters priced at the built-in catalog's prices for the requested model.
    #
    # The catalog installs its price here rather than being required from this
    # file: the catalog's entries carry `ProviderId`s, so requiring it would pull
    # the whole provider tree in ahead of the client capability modules that the
    # provider files include, and a probe that builds one file alone could not
    # load. The direction is `catalog` → this file, never back.
    module Priced
      # The providers whose replies the catalog does not price: ChatGPT and
      # Copilot bill a subscription, not the per-token API rates the catalog
      # lists, and an Ollama server is usually local, while the catalog's prices
      # are Ollama Cloud's and the reply does not say which served it.
      UNPRICED = %w[chatgpt copilot ollama]

      # What `provider`'s `model` costs for `usage` at the built-in catalog's
      # prices, or nil when it has no price for it. `src/crig/catalog/catalog.cr`
      # installs it once, at load.
      @@catalog_cost : (String, String, Crig::Completion::Usage -> Crig::Completion::Cost?)?

      def self.catalog_cost=(
        hook : (String, String, Crig::Completion::Usage -> Crig::Completion::Cost?)?,
      ) : Nil
        @@catalog_cost = hook
      end

      # `usage` with its cost: the one the provider reported, else the counters
      # priced at the catalog's prices for `model`. Nothing is made up: a
      # provider the catalog does not bill, a model it does not price and a reply
      # missing a counter all leave the cost as it was.
      def self.usage(
        usage : Crig::Completion::Usage,
        provider : String,
        model : String,
      ) : Crig::Completion::Usage
        return usage if usage.cost
        return usage if UNPRICED.includes?(provider)

        hook = @@catalog_cost
        return usage unless hook

        usage.cost(hook.call(provider, model, usage))
      end
    end
  end
end
