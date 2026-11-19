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

      # The verdict's wire form (upstream's derived serde): every field is
      # written, null where the provider said nothing — a reader of a sparse
      # verdict can tell which fields this snapshot spoke about.
      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "finish_reason", @finish_reason
          json.field "block_reason", @block_reason
          json.field "detail", @detail
          json.field "model", @model
        end
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        new(
          finish_reason: value["finish_reason"]?.try(&.as_s?),
          block_reason: value["block_reason"]?.try(&.as_s?),
          detail: value["detail"]?.try(&.as_s?),
          model: value["model"]?.try(&.as_s?),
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
