require "http/client"
require "./route"
require "../../../completion/request"

module Crig
  module Providers
    module OpenAI
      module Wire
        # A dialect's completion envelope (upstream
        # `providers::openai::wire::CompletionEnvelope`): the headers a
        # dialect stamps onto an authenticated completion request. It runs
        # after the shared authentication and identity step, so a hook may
        # replace the credential header rather than add a second one.
        #
        # Upstream passes an `http::request::Builder` and returns it; the port
        # passes the request's headers and the hook mutates them, because a
        # Crystal header map is the same object at every step. A header name or
        # value the map refuses raises `ArgumentError`, which the encoders
        # report as an `EncodeError` exactly as upstream's builder error is
        # returned when the encoder finishes the request.
        alias CompletionEnvelope = Proc(
          OpenAIConfig,
          Crig::Completion::Request::CompletionRequest,
          HTTP::Headers,
          Nil,
        )

        # A dialect's modality envelope (upstream
        # `providers::openai::wire::ModalityEnvelope`): the headers every
        # modality request (embeddings, listing, verification, transcription,
        # images, speech) carries, stamped on the finished request. It runs
        # after shared authentication, so a hook may replace the credential
        # header rather than add a second one.
        alias ModalityEnvelope = Proc(OpenAIConfig, HTTP::Request, Nil)

        # Optional executable extensions to the shared OpenAI dialect
        # (upstream `wire::DialectHooks`).
        #
        # A host stores this value beside a dialect's quirks; equality means
        # the same extension definition (Crystal compares a proc by its code
        # and captured values), not equality of arbitrary behavior. That is
        # what lets named dialect persistence reject replaced hooks without
        # interpreting them.
        struct DialectHooks
          # Derive a default endpoint from a credential. `nil` uses the
          # dialect's static URL. Consulted only at construction, never on
          # credential replacement.
          getter default_endpoint : Proc(String, String?)?
          # Select the default route for a model, unless the configuration
          # chose a route.
          getter model_route : Proc(String, Route)?
          # Apply the completion envelope after shared authentication and
          # identity. Called once by either completion encoder.
          getter completion_envelope : CompletionEnvelope?
          # Stamp the envelope every modality request carries.
          getter modality_envelope : ModalityEnvelope?

          def initialize(
            @default_endpoint : Proc(String, String?)? = nil,
            @model_route : Proc(String, Route)? = nil,
            @completion_envelope : CompletionEnvelope? = nil,
            @modality_envelope : ModalityEnvelope? = nil,
          )
          end
        end
      end
    end
  end
end
