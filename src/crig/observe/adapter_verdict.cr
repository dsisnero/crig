module Crig
  module Observe
    # Sparse provider metadata an observation projector reads off a payload
    # (upstream `observe::adapter::AdapterVerdict`, #2502). A present field
    # supersedes its previous value; absent fields are not updates.
    struct AdapterVerdict
      # Provider finish code, including unknown codes after scrubbing.
      getter finish_reason : String?
      # Provider prompt-block/refusal reason, when reported.
      getter block_reason : String?
      # Provider detail accompanying a finish/block reason.
      getter detail : String?
      # Actual provider model/version, not the requested alias.
      getter model : String?

      def initialize(
        @finish_reason : String? = nil,
        @block_reason : String? = nil,
        @detail : String? = nil,
        @model : String? = nil,
      )
      end

      # Whether the verdict says nothing, in which case it is not an event of
      # its own.
      def default? : Bool
        @finish_reason.nil? && @block_reason.nil? && @detail.nil? && @model.nil?
      end
    end
  end
end
