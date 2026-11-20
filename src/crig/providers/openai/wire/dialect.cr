require "./auth"
require "./caller_identity"
require "./responses_quirks"
require "./embedding_quirks"
require "./transcription_body"
require "./image_body"
require "./speech_body"
require "./route"
require "./chat/quirks"

module Crig
  module Providers
    module OpenAI
      module Wire
        # A stored dialect that this build cannot reconstruct, or a modified
        # definition named only by its name (upstream `named_dialect`).
        class DialectError < Exception
        end

        # Everything about a dialect that is not its identity (upstream
        # `wire::Quirks`, #2538): how it authenticates, which completion
        # endpoint it serves, where each operation lives, and the one body
        # rewrite its Chat route needs.
        #
        # The Chat rules stay in [`Chat::Quirks`], which the Chat wire reads
        # directly, so the wire and this table cannot disagree. The non-chat
        # operations the remaining paths name are not ported yet; the paths
        # are recorded here so a ported operation resolves them the way
        # upstream records them.
        struct Quirks
          # What the dialect adds to the Chat Completions wire.
          getter chat : Chat::Quirks
          # How the dialect authenticates.
          getter auth : Auth
          # Which completion endpoint the dialect serves as its flagship.
          getter completion_route : Route
          # The embeddings path.
          getter embeddings_path : String
          # The model-listing path.
          getter models_path : String
          # The path a credential check hits. Empty means the dialect offers
          # no check that does not consume tokens.
          getter verify_path : String
          # The transcription path.
          getter transcription_path : String
          # Which body the transcription endpoint takes.
          getter transcription_body : TranscriptionBody
          # Which body and reply the image endpoint takes.
          getter image_body : ImageBody
          # Which body and reply the speech endpoint takes.
          getter speech_body : SpeechBody
          # The image-generation path.
          getter image_generation_path : String
          # The speech path.
          getter audio_generation_path : String
          # Paths a server serves at its root rather than under the base URL's
          # version segment (`llama-server`'s operational routes).
          getter root_relative_routes : Array(String)
          # Whether the model is the modality endpoint's *path* rather than a
          # body field (Hugging Face's router addresses `/{model}`).
          getter? model_is_modality_path : Bool
          # The rerank path, or empty when the dialect offers no reranking.
          getter rerank_path : String
          # Most documents the dialect's reranking endpoint takes in one
          # request (zero when it offers none).
          getter rerank_max_documents : Int32
          # Whether the rerank request names the model in its body.
          getter? rerank_sends_model_field : Bool
          # A second environment variable naming the base URL, kept because
          # the provider documents both spellings.
          getter base_url_env_alias : String?
          # The environment variable naming the account a credential belongs
          # to (`ChatGPT-Account-Id`).
          getter account_id_env : String?
          # Instructions this gateway expects every turn to carry, merged ahead
          # of the caller's preamble.
          getter default_instructions : String?
          # The environment variable overriding the default instructions.
          getter instructions_env : String?
          # The caller identity this gateway requires on every request.
          getter identity : Identity?
          # What the Responses endpoint accepts.
          getter responses : ResponsesQuirks
          # What the embeddings endpoint accepts.
          getter embedding : EmbeddingQuirks

          def initialize(
            @chat : Chat::Quirks = Chat::Quirks.openai,
            @auth : Auth = Auth::Bearer,
            @completion_route : Route = Route::Chat,
            @embeddings_path : String = "/embeddings",
            @models_path : String = "/models",
            @verify_path : String = "/models",
            @transcription_path : String = "/audio/transcriptions",
            @transcription_body : TranscriptionBody = TranscriptionBody::Multipart,
            @image_body : ImageBody = ImageBody::OpenAi,
            @speech_body : SpeechBody = SpeechBody::OpenAi,
            @image_generation_path : String = "/images/generations",
            @audio_generation_path : String = "/audio/speech",
            @root_relative_routes : Array(String) = [] of String,
            @model_is_modality_path : Bool = false,
            @rerank_path : String = "",
            @rerank_max_documents : Int32 = 0,
            @rerank_sends_model_field : Bool = true,
            @base_url_env_alias : String? = nil,
            @account_id_env : String? = nil,
            @default_instructions : String? = nil,
            @instructions_env : String? = nil,
            @identity : Identity? = nil,
            @responses : ResponsesQuirks = ResponsesQuirks.openai,
            @embedding : EmbeddingQuirks = EmbeddingQuirks.openai,
          )
          end

          # The baseline every compatible service shares: bearer auth, the
          # Chat Completions route, and the OpenAI paths.
          def self.openai : self
            new
          end

          # How the dialect addresses a model in the URL, which the Chat wire
          # applies to its own target.
          def routing : Chat::Routing
            @chat.routing
          end
        end

        # A registered OpenAI-compatible provider (upstream `wire::Dialect`,
        # #2538): its name, where it lives, the variable holding its
        # credential, and its [`Quirks`].
        #
        # A dialect is an identity, so its stored form is its name; a value
        # that is not the registered constant of that name cannot be persisted
        # by name without losing its payload.
        struct Dialect
          # The provider descriptor name, as records and telemetry name it.
          getter name : String
          # The default base URL. Empty when the dialect has no shared host
          # (Azure's endpoint is the caller's own resource).
          getter base_url : String
          # The environment variable holding the credential.
          getter api_key_env : String
          # The environment variable overriding the base URL, when the
          # provider has one.
          getter base_url_env : String?
          # The reply header carrying the provider's transport request id.
          getter request_id_header : String?
          # A second credential this dialect accepts, with its own variable
          # and header. Nil for every dialect but Azure.
          getter alternate_auth : AuthAlternative?
          # The endpoint a credential selects, when the vendor's host follows its
          # token (upstream `Dialect::default_endpoint`): Copilot's session token
          # names the account's own host. A caller's own base URL still wins.
          getter default_endpoint : Proc(String, String?)?
          # Everything that is not identity.
          getter quirks : Quirks

          def initialize(
            @name : String,
            @base_url : String,
            @api_key_env : String,
            @base_url_env : String? = nil,
            @request_id_header : String? = nil,
            @alternate_auth : AuthAlternative? = nil,
            @quirks : Quirks = Quirks.openai,
            @default_endpoint : Proc(String, String?)? = nil,
          )
          end

          # A dialect with default quirks and the supplied identity.
          def self.gateway(name : String, base_url : String, api_key_env : String) : self
            new(name, base_url, api_key_env)
          end

          # This dialect with `quirks`.
          def with_quirks(quirks : Quirks) : self
            self.class.new(
              @name,
              @base_url,
              @api_key_env,
              @base_url_env,
              @request_id_header,
              @alternate_auth,
              quirks,
              @default_endpoint,
            )
          end

          # This dialect at another base URL, which is how a regional endpoint
          # (`MINIMAX_CHINA`) is stated.
          def with_base_url(base_url : String) : self
            self.class.new(
              @name,
              base_url,
              @api_key_env,
              @base_url_env,
              @request_id_header,
              @alternate_auth,
              @quirks,
              @default_endpoint,
            )
          end

          # The dialect's stored form: its registered name.
          def to_json(json : JSON::Builder) : Nil
            unless Dialects.by_name(@name) == self
              raise DialectError.new(
                "an unregistered or modified OpenAI dialect cannot be persisted by name; " \
                "use configuration overrides"
              )
            end
            json.string(@name)
          end

          # The dialect a stored name resolves to, or an error naming it when
          # this build has no such provider.
          def self.from_json(string : String) : self
            from_json_value(JSON.parse(string))
          end

          def self.from_json_value(value : JSON::Any) : self
            name = value.as_s? || raise DialectError.new("an OpenAI dialect is stored by name")
            Dialects.by_name(name) || raise DialectError.new(
              "`#{name}` is not a registered OpenAI dialect"
            )
          end
        end
      end
    end
  end
end
