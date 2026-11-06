require "http/client"
require "json"
require "uri"
require "../../wire/secret"

module Crig
  module Providers
    module Cohere
      # The settings of a Cohere provider (upstream `CohereConfig`, #2546):
      # serializable, with the credential never written out, so a host may store
      # one and rebuild its client from it.
      struct CohereConfig
        include JSON::Serializable

        # The credential, sent as `Authorization: Bearer`.
        getter api_key : Crig::Wire::Secret
        # The API root, without a trailing slash.
        getter base_url : String

        # A credential (a bare string or an already-redacted secret) and an API
        # root.
        def initialize(
          api_key : String | Crig::Wire::Secret = Crig::Wire::Secret.new,
          @base_url : String = COHERE_API_BASE_URL,
        )
          @api_key = api_key.is_a?(Crig::Wire::Secret) ? api_key : Crig::Wire::Secret.from(api_key)
        end

        # Cohere from `COHERE_API_KEY`.
        def self.from_env : self
          new(ENV["COHERE_API_KEY"]? || raise "COHERE_API_KEY not set")
        end

        # Point the client at another API root.
        def with_base_url(base_url : String) : self
          self.class.new(@api_key, base_url.rstrip('/'))
        end

        # Re-supply the credential a reloaded configuration no longer carries.
        def with_api_key(api_key : String | Crig::Wire::Secret) : self
          self.class.new(api_key, @base_url)
        end

        # The chat wire for `model` (upstream `CohereConfig::completion`).
        def completion(model : String) : Wire::Chat
          Wire::Chat.new(self, model)
        end

        # The text-embedding wire for `model`, reporting the width the caller
        # named or the model's published one (upstream `CohereConfig::embedding`).
        def embedding(model : String, ndims : Int32? = nil) : Wire::Embeddings
          width = ndims || Cohere.model_dimensions_from_identifier(model) || 0
          Wire::Embeddings.new(self, model, width)
        end

        # The image-embedding wire (upstream `CohereConfig::image_embedding`).
        # Cohere Embed v3 embeds images with one fixed model, so this wire names
        # no model of its own.
        def image_embedding : Wire::ImageEmbeddings
          Wire::ImageEmbeddings.new(self)
        end

        # A JSON `POST` to `path`, authenticated the way every Cohere route is.
        def post_request(path : String) : HTTP::Request
          request = HTTP::Request.new("POST", URI.parse("#{@base_url}#{path}").request_target)
          request.headers["Content-Type"] = "application/json"
          request.headers["Authorization"] = "Bearer #{@api_key.expose}"
          request
        end
      end
    end
  end
end
