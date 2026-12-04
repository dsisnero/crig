module Crig
  module Completion
    struct ResponseIdentity
      getter response_id : String?
      getter provider_request_id : String?

      def initialize(@response_id : String? = nil, @provider_request_id : String? = nil)
      end
    end
  end
end
