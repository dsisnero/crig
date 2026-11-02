require "json"
require "../wire/reply"

module Crig
  module Operation
    # A modality response the driver writes its facts onto (upstream
    # `operation::modality::Stamp`, #2538): the provider, the transport
    # request id and the reply document, with a model or id the provider
    # reported empty dropped.
    #
    # Upstream implements the trait once per response type with a macro;
    # Crystal duck-types the accessors, so one module serves every response
    # that carries them (today the embedding response, as its operations are
    # the ones ported).
    module Stamp
      # Write the driver's facts over whatever the decoder recorded.
      def stamp(reply : Crig::Wire::Reply) : Nil
        self.provider = reply.provider
        self.provider_request_id = Stamp.reported(reply.provider_request_id)
        self.raw = reply.raw
        self.model = Stamp.reported(model)
        self.response_id = Stamp.reported(response_id)
      end

      # An id the transport did not report, or reported empty, is no id
      # (upstream `provider_response::reported`).
      def self.reported(value : String?) : String?
        value unless value.nil? || value.empty?
      end
    end
  end
end
