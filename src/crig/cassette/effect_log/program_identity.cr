require "json"
require "../../effect/effect_row"

module Crig
  module Cassette
    module EffectLog
      # One program's identity in a shared log: its required effect row and the
      # stable hash of its policy — what `Header#run_spec` is for a single agent
      # (upstream `ProgramIdentity`).
      struct ProgramIdentity
        # Every key the program could dispatch to, with the family it needs.
        getter required : Crig::Effect::EffectRow
        # `EffectLog.stable_hash` of the program's policy.
        getter policy : UInt64

        def initialize(@required : Crig::Effect::EffectRow, @policy : UInt64)
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "required" { @required.to_json(json) }
            json.field "policy", @policy
          end
        end

        # Unknown keys are refused, as upstream's `deny_unknown_fields` does.
        def self.new(pull : JSON::PullParser) : self
          required = nil.as(Crig::Effect::EffectRow?)
          policy = nil.as(UInt64?)
          pull.read_object do |key|
            case key
            when "required" then required = Crig::Effect::EffectRow.new(pull)
            when "policy"   then policy = pull.read_int.to_u64
            else                 raise unknown_key(key)
            end
          end
          if required.nil? || policy.nil?
            raise Crig::ProviderError.response("A program identity requires its required row and policy")
          end

          new(required, policy)
        end

        def ==(other : self) : Bool
          @required.to_json == other.required.to_json && @policy == other.policy
        end

        private def self.unknown_key(key : String) : Crig::ProviderError
          Crig::ProviderError.response("unknown field `#{key}` in a program identity")
        end
      end
    end
  end
end
