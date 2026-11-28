module Crig
  module Completion
    struct ResponseIdentity
      getter message_id : String?
      getter response_id : String?
      getter provider_request_id : String?

      def initialize(@message_id : String? = nil, @response_id : String? = nil, @provider_request_id : String? = nil)
      end
    end
  end
end
