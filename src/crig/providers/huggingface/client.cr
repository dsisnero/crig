module Crig
  module Providers
    module HuggingFace
      HUGGINGFACE_API_BASE_URL = "https://router.huggingface.co"

      # The backend the router forwards to. The port used to carry its own twin
      # vocabulary here; it is now the wire's `SubRoute` (upstream `wire::
      # SubRoute`, #2538), so the chat rewrite can qualify a model without the
      # provider pre-qualifying it. `SubProvider`/`SubProviderKind` stay as the
      # provider-side spellings of the same values.
      alias SubProviderKind = Crig::Providers::OpenAI::Wire::SubRoute::Kind
      alias SubProvider = Crig::Providers::OpenAI::Wire::SubRoute

      struct HuggingFaceExt
        getter subprovider : SubProvider

        def initialize(@subprovider : SubProvider = SubProvider.hf_inference)
        end
      end

      struct HuggingFaceBuilder
        getter subprovider : SubProvider

        def initialize(@subprovider : SubProvider = SubProvider.hf_inference)
        end
      end

      struct ClientBuilder
        getter api_key : String?
        getter base_url : String
        getter subprovider : SubProvider

        def initialize(
          @api_key : String? = nil,
          @base_url : String = HUGGINGFACE_API_BASE_URL,
          @subprovider : SubProvider = SubProvider.hf_inference,
        )
        end

        def api_key(api_key : String) : self
          self.class.new(api_key, @base_url, @subprovider)
        end

        def base_url(base_url : String) : self
          self.class.new(@api_key, base_url, @subprovider)
        end

        def subprovider(subprovider : SubProvider) : self
          self.class.new(@api_key, @base_url, subprovider)
        end

        def build : Client
          key = @api_key || raise "HUGGINGFACE_API_KEY is not set"
          Client.new(key, @base_url, @subprovider)
        end
      end

      struct Client
        getter api_key : Crig::BearerAuth
        getter base_url : String
        # The backend the router forwards to, as the wire's `SubRoute`; the chat
        # half hands it to `ChatWire` and the modality halves gate on it.
        getter subprovider : SubProvider

        def initialize(@api_key : Crig::BearerAuth, @base_url : String = HUGGINGFACE_API_BASE_URL, @subprovider : SubProvider = SubProvider.hf_inference)
        end

        def self.new(api_key : String, base_url : String = HUGGINGFACE_API_BASE_URL, subprovider : SubProvider = SubProvider.hf_inference) : self
          new(Crig::BearerAuth.new(api_key), base_url, subprovider)
        end

        def self.builder : ClientBuilder
          ClientBuilder.new
        end

        def self.from_env : self
          api_key = ENV["HUGGINGFACE_API_KEY"]? || raise "HUGGINGFACE_API_KEY is not set"
          new(api_key)
        end

        def self.from_val(input : String) : self
          new(input)
        end

        # The router's modality URLs: `{base}/{sub-provider}/{model}`, the shape
        # the router serves transcription and image generation at. The chat half
        # does not use this — it drives the wire, whose path is the dialect's.
        def build_uri(path : String) : String
          "#{@base_url.rstrip('/')}/#{subprovider}/#{path.lstrip('/')}"
        end

        def post_json(path : String, body : String, accept : String = "application/json") : HTTP::Client::Response
          HTTP::Client.exec(
            "POST",
            build_uri(path),
            headers: HTTP::Headers{
              "Authorization" => "Bearer #{@api_key.token}",
              "Content-Type"  => "application/json",
              "Accept"        => accept,
            },
            body: body,
          )
        end

        def completion_model(model : String) : CompletionModel
          CompletionModel.new(self, model)
        end

        def transcription_model(model : String) : TranscriptionModel
          TranscriptionModel.new(self, model)
        end

        def image_generation_model(model : String) : ImageGenerationModel
          ImageGenerationModel.new(self, model)
        end
      end
    end
  end
end
