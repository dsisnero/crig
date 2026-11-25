require "json"

module Crig
  module Wire
    # What the driver learned about a reply beyond its events (upstream
    # #2538).
    struct Reply
      # The provider descriptor name, for the response's `provider` field.
      getter provider : String
      # The reply's provider document (a completion's `raw`): the whole body
      # when it is one JSON document, else what the decoder recorded, else
      # `null`.
      getter raw : JSON::Any
      # The provider's transport request id from the reply headers.
      getter provider_request_id : String?
      # The API of the route that answered (`Wire::Descriptor#api`), which a
      # reply's typed extras are read against: a route that carries no typed
      # options states none.
      getter api : String?

      def initialize(
        @provider : String,
        @raw : JSON::Any = JSON::Any.new(nil),
        @provider_request_id : String? = nil,
        @api : String? = nil,
      )
      end
    end
  end
end
