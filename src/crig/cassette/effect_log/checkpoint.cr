require "json"
require "../../effect/effect_id"

module Crig
  module Cassette
    module EffectLog
      # A suspended log position, the expected next record id, and driver-owned
      # state (upstream `Checkpoint`). Resuming requires a tail whose first id is
      # `next`; a checkpoint at the end of the log requires an empty tail.
      struct Checkpoint(S)
        # The checkpoint envelope format ([CHECKPOINT_FORMAT]).
        getter format : UInt32
        # The position in the log: `at` records were performed before it.
        getter at : Int32
        # The id of the record the tail begins with; nil when the checkpoint ends
        # the log.
        getter next : Crig::Effect::EffectId?
        # What the driver persists, in its own type.
        getter state : S

        def initialize(
          @at : Int32,
          @state : S,
          @format : UInt32 = CHECKPOINT_FORMAT,
          @next : Crig::Effect::EffectId? = nil,
        )
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "format", @format
            json.field "at", @at
            if following = @next
              json.field "next", following
            end
            json.field "state" { @state.to_json(json) }
          end
        end

        # Read a checkpoint back: the envelope's fields are validated, and the
        # state is read as the caller's type `S`.
        def self.new(pull : JSON::PullParser) : self
          format = nil.as(UInt32?)
          at = nil.as(Int32?)
          following = nil.as(Crig::Effect::EffectId?)
          state = nil.as(S?)
          pull.read_object do |key|
            case key
            when "format" then format = pull.read_int.to_u32
            when "at"     then at = pull.read_int.to_i32
            when "next"   then following = Crig::Effect::EffectId.new(pull)
            when "state"  then state = S.from_json(pull.read_raw)
            else               raise Crig::ProviderError.response("unknown field `#{key}` in a checkpoint")
            end
          end
          if format.nil? || at.nil? || state.nil?
            raise Crig::ProviderError.response("A checkpoint requires its format, position and state")
          end

          new(at, state, format, following)
        end

        def self.from_json(string : String) : self
          new(JSON::PullParser.new(string))
        end

        def ==(other : self) : Bool
          @format == other.format && @at == other.at && @next == other.next &&
            @state.to_json == other.state.to_json
        end
      end
    end
  end
end
