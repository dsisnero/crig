require "json"

module Crig
  module Observe
    # Sparse provider metadata an observation projector reads off a payload
    # (upstream `observe::adapter::AdapterVerdict`, #2502). A present field
    # supersedes its previous value; absent fields are not updates, and the wire
    # form states every field (null where the provider said nothing) so a reader
    # can tell which fields this snapshot spoke about.
    struct AdapterVerdict
      include JSON::Serializable

      # Provider finish code, including unknown codes after scrubbing.
      @[JSON::Field(emit_null: true)]
      getter finish_reason : String?
      # Provider prompt-block/refusal reason, when reported.
      @[JSON::Field(emit_null: true)]
      getter block_reason : String?
      # Provider detail accompanying a finish/block reason.
      @[JSON::Field(emit_null: true)]
      getter detail : String?
      # Actual provider model/version, not the requested alias.
      @[JSON::Field(emit_null: true)]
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
