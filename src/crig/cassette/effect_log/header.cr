require "json"
require "../../effect/delivery"
require "../../effect/effect_id"
require "../../effect/effect_row"
require "../../effect/handler_descriptor"
require "../../serve/serving_policy"
require "./program_identity"
require "./recorded_stream_error"

module Crig
  module Cassette
    module EffectLog
      # Recorded run identity, handler declarations, and optional delivery
      # metadata, used to validate replay compatibility (upstream `LogHeader`).
      #
      # Deserialization refuses unknown fields, and headers have no global format
      # number: a retired field is an error rather than a silently ignored key.
      class Header
        # Consumer-visible deliveries, in observation order, when the runtime
        # recorded schedule boundaries. Nil supplies no delivery guarantee. A
        # batch groups transitions observed in one pass; it is not a clock.
        property deliveries : Array(Crig::Effect::Delivery)?
        # Reasons this recording cannot establish policy-visible delivery.
        # Exchange replay remains possible; exact policy mode must refuse it.
        property delivery_limitations : Array(String)
        # Error items omitted from `EffectRecord#events`, at their original
        # positions among all stream items. Empty for streams without errors.
        property stream_errors : Hash(Crig::Effect::EffectId, Array(RecordedStreamError))
        # A hash of the run spec the run was recorded under, when an agent
        # recorded it (nil for a bare record). An agent that replays compares it
        # with its own.
        property run_spec : UInt64?
        # The handlers registered when recording began, stamped with their keys.
        property handlers : Array(Crig::Effect::HandlerDescriptor)
        # The effect signature: which keys the run performed effects on, and of
        # which family, derived from the trace.
        property signature : Crig::Effect::EffectRow
        # Ordered hook type names, with nested stacks flattened. Replay requires
        # the same stack because hooks execute again.
        property hooks : Array(String)
        # The program's required effect row at record time: every key it could
        # dispatch to with the family it needs. A replay checks this row against
        # what the log's handlers serve, not only against what happened to be
        # dispatched.
        property required : Crig::Effect::EffectRow
        # The recorded serving policy, when known.
        property bus : Crig::Serve::ServingPolicy?
        # Required effects and policy hashes per `EffectRecord#scope` for shared
        # logs. Single-agent logs use `run_spec` and `required` instead.
        property programs : Hash(String, ProgramIdentity)

        def initialize(
          @deliveries : Array(Crig::Effect::Delivery)? = nil,
          @delivery_limitations : Array(String) = [] of String,
          @stream_errors : Hash(Crig::Effect::EffectId, Array(RecordedStreamError)) = {} of Crig::Effect::EffectId => Array(RecordedStreamError),
          @run_spec : UInt64? = nil,
          @handlers : Array(Crig::Effect::HandlerDescriptor) = [] of Crig::Effect::HandlerDescriptor,
          @signature : Crig::Effect::EffectRow = Crig::Effect::EffectRow.new,
          @hooks : Array(String) = [] of String,
          @required : Crig::Effect::EffectRow = Crig::Effect::EffectRow.new,
          @bus : Crig::Serve::ServingPolicy? = nil,
          @programs : Hash(String, ProgramIdentity) = {} of String => ProgramIdentity,
        )
        end

        # The header a bare log carries (upstream's `Default`).
        def self.default : self
          new
        end

        # A copy, with the collections duplicated so a taken log cannot be
        # changed by the recorder that took it.
        def copy : self
          Header.new(
            deliveries: @deliveries.try(&.dup),
            delivery_limitations: @delivery_limitations.dup,
            stream_errors: @stream_errors.dup,
            run_spec: @run_spec,
            handlers: @handlers.dup,
            signature: @signature,
            hooks: @hooks.dup,
            required: @required,
            bus: @bus,
            programs: @programs.dup,
          )
        end

        # The fields upstream writes, in its order: the optional ones only when
        # they carry something, `handlers`/`signature`/`hooks`/`required` always.
        def to_json(json : JSON::Builder) : Nil
          json.object do
            if deliveries = @deliveries
              json.field "deliveries" do
                json.array { deliveries.each(&.to_json(json)) }
              end
            end
            unless @delivery_limitations.empty?
              json.field "delivery_limitations" do
                json.array { @delivery_limitations.each { |reason| json.string(reason) } }
              end
            end
            unless @stream_errors.empty?
              json.field "stream_errors" do
                json.object do
                  @stream_errors.each do |id, errors|
                    json.field(id.to_s) do
                      json.array { errors.each(&.to_json(json)) }
                    end
                  end
                end
              end
            end
            if run_spec = @run_spec
              json.field "run_spec", run_spec
            end
            json.field "handlers" do
              json.array { @handlers.each(&.to_json(json)) }
            end
            json.field "signature" { @signature.to_json(json) }
            json.field "hooks" do
              json.array { @hooks.each { |hook| json.string(hook) } }
            end
            json.field "required" { @required.to_json(json) }
            if bus = @bus
              json.field "bus" { bus.to_json(json) }
            end
            unless @programs.empty?
              json.field "programs" do
                json.object do
                  @programs.each do |scope, identity|
                    json.field(scope) { identity.to_json(json) }
                  end
                end
              end
            end
          end
        end

        # A header with an unknown field — a retired `format` number included —
        # is refused on load rather than ignored (upstream `deny_unknown_fields`).
        def self.new(pull : JSON::PullParser) : self
          header = new
          pull.read_object do |key|
            case key
            when "deliveries"
              deliveries = [] of Crig::Effect::Delivery
              pull.read_array { deliveries << Crig::Effect::Delivery.new(pull) }
              header.deliveries = deliveries
            when "delivery_limitations"
              reasons = [] of String
              pull.read_array { reasons << pull.read_string }
              header.delivery_limitations = reasons
            when "stream_errors"
              errors = {} of Crig::Effect::EffectId => Array(RecordedStreamError)
              pull.read_object do |id|
                recorded = [] of RecordedStreamError
                pull.read_array { recorded << RecordedStreamError.new(pull) }
                errors[Crig::Effect::EffectId.from_raw(entry_id(id))] = recorded
              end
              header.stream_errors = errors
            when "run_spec"
              header.run_spec = pull.read_int.to_u64
            when "handlers"
              handlers = [] of Crig::Effect::HandlerDescriptor
              pull.read_array { handlers << Crig::Effect::HandlerDescriptor.new(pull) }
              header.handlers = handlers
            when "signature"
              header.signature = Crig::Effect::EffectRow.new(pull)
            when "hooks"
              hooks = [] of String
              pull.read_array { hooks << pull.read_string }
              header.hooks = hooks
            when "required"
              header.required = Crig::Effect::EffectRow.new(pull)
            when "bus"
              header.bus = Crig::Serve::ServingPolicy.new(pull)
            when "programs"
              programs = {} of String => ProgramIdentity
              pull.read_object { |scope| programs[scope] = ProgramIdentity.new(pull) }
              header.programs = programs
            else
              raise Crig::ProviderError.response("unknown field `#{key}` in a recorded log header")
            end
          end
          header
        end

        # A stored effect id, read from its `effect:<n>` spelling.
        private def self.entry_id(text : String) : UInt64
          digits = text.starts_with?("effect:") ? text[7..] : text
          digits.to_u64? || raise Crig::ProviderError.response("`#{text}` is not an effect id")
        end

        # Value equality, over the serialized form: both sides write the same key
        # order, so this is the comparison the replay rules need.
        def ==(other : self) : Bool
          to_json == other.to_json
        end
      end
    end
  end
end
