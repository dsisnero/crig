require "json"
require "../../wire/secret"

module Crig
  module Providers
    module Gemini
      # The settings of a Gemini provider (upstream `GeminiConfig`,
      # `providers/gemini/mod.rs`, #2546): serializable, with the credential
      # never written out, so a host may store one and rebuild its client from
      # it.
      struct GeminiConfig
        include JSON::Serializable

        # The header that authenticates an Interactions-family request (upstream
        # `GeminiConfig::INTERACTIONS_KEY_HEADER`): that family sends its
        # credential here rather than in the `?key=` query.
        INTERACTIONS_KEY_HEADER = "x-goog-api-key"

        # The credential, sent as the `?key=` query (or `x-goog-api-key` on the
        # interactions family).
        getter api_key : Crig::Wire::Secret
        # The API root every route builds its URI from.
        getter base_url : String

        # A credential (a bare string or an already-redacted secret) and an API
        # root.
        def initialize(
          api_key : String | Crig::Wire::Secret = Crig::Wire::Secret.new,
          @base_url : String = GEMINI_API_BASE_URL,
        )
          @api_key = api_key.is_a?(Crig::Wire::Secret) ? api_key : Crig::Wire::Secret.from(api_key)
        end

        # Gemini from `GEMINI_API_KEY`.
        def self.from_env : self
          new(ENV["GEMINI_API_KEY"]? || raise "GEMINI_API_KEY not set")
        end

        # Send to a different API root (a proxy, a regional endpoint).
        def with_base_url(base_url : String) : self
          self.class.new(@api_key, base_url)
        end

        # Re-supply the credential a reloaded configuration no longer carries.
        def with_api_key(api_key : String | Crig::Wire::Secret) : self
          self.class.new(api_key, @base_url)
        end

        # The `generateContent` / `streamGenerateContent` completion wire
        # (upstream `GeminiConfig::completion`).
        def completion(model : String) : Wire::GenerateContent
          Wire::GenerateContent.new(self, model)
        end

        # The Interactions API completion wire (upstream
        # `GeminiConfig::interactions`).
        def interactions(model : String) : Interactions::Wire::Interactions
          Interactions::Wire::Interactions.new(self, model)
        end

        # A wire reading an existing interaction, or resuming its stream
        # (upstream `GeminiConfig::interaction`).
        def interaction(interaction_id : String) : Interactions::Wire::InteractionResume
          Interactions::Wire::InteractionResume.new(self, interaction_id)
        end

        # [`#interaction`], resuming a streamed read after the last event the
        # consumer saw (upstream `GeminiConfig::interaction_resumed`).
        def interaction_resumed(interaction_id : String, last_event_id : String? = nil) : Interactions::Wire::InteractionResume
          wire = interaction(interaction_id)
          last_event_id ? wire.after_event(last_event_id) : wire
        end

        # The batch embedding wire (upstream `GeminiConfig::embedding`): the
        # caller's width, else the model's published one, else `768`.
        def embedding(model : String, ndims : Int32? = nil) : Wire::Embeddings
          Wire::Embeddings.new(self, model, ndims)
        end

        # The model-listing wire (upstream `GeminiConfig::models`).
        def models : Wire::Models
          Wire::Models.new(self)
        end

        # The Interactions family's model-listing wire (upstream
        # `GeminiConfig::interactions_models`): the same route, the credential
        # in an `x-goog-api-key` header.
        def interactions_models : Wire::InteractionsModels
          Wire::InteractionsModels.new(self)
        end

        # Build a GenerateContent URI, appending the API key after any path
        # query. The credential is part of the URI, so it must not be logged.
        def uri(path : String) : String
          trimmed = path.lstrip('/')
          separator = trimmed.includes?('?') ? "&" : "?"
          "#{@base_url.rstrip('/')}/#{trimmed}#{separator}key=#{@api_key.expose}"
        end

        # The URI for an Interactions-family `path`. No key: that family
        # authenticates by the `x-goog-api-key` header instead.
        def interactions_uri(path : String) : String
          "#{@base_url.rstrip('/')}/#{path.lstrip('/')}"
        end
      end
    end
  end
end
