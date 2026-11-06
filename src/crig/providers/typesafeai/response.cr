require "json"
require "../../completion"
require "../../wire/reply"

module Crig
  module Providers
    module Typesafeai
      # One evaluation reply (upstream `types.rs::Response`): the answers keyed
      # by question id, the model that produced them, and the token accounting
      # when the provider reports it.
      #
      # The answers stay JSON here: a typed answer (`decode.rs`/`questions.rs`)
      # is a later slice, so this slice preserves what the provider sent rather
      # than inventing a shape for it.
      struct Response
        include JSON::Serializable

        # The model identifier the provider returned.
        getter model : String
        # The answer object, keyed by question id.
        getter answers : JSON::Any
        # Token accounting, when the provider reported any.
        getter usage : Crig::Completion::Usage?

        # Transport request identifier for diagnostics, written by the fold.
        @[JSON::Field(ignore: true)]
        property provider_request_id : String? = nil
        # The whole reply document, including fields this type does not model.
        @[JSON::Field(ignore: true)]
        property raw : JSON::Any = JSON::Any.new(nil)

        def initialize(
          @model : String,
          @answers : JSON::Any,
          @usage : Crig::Completion::Usage? = nil,
          @provider_request_id : String? = nil,
          @raw : JSON::Any = JSON::Any.new(nil),
        )
        end

        # Write the driver's facts onto the reply (upstream's `Evaluation`
        # fold): the transport's request id and the whole document.
        def stamp(reply : Crig::Wire::Reply) : Nil
          @provider_request_id = reply.provider_request_id
          @raw = reply.raw
        end

        # The answer to `question`, or nil when the provider returned none.
        def answer(question : String) : JSON::Any?
          @answers[question]?
        end
      end
    end
  end
end
