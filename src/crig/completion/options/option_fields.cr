module Crig
  module Completion
    module Options
      # Every option but the policy, as a wire's `map_options` reads it
      # (upstream `OptionFields`, v0.44 #2750). Upstream destructures it with no
      # `..`, so a new option fails to compile in every wire until it answers for
      # it; Crystal has no such destructure, so an `OptionMap`'s constructor takes
      # one required argument per field for the same effect.
      #
      # The values are copied here rather than borrowed: every option is an
      # immutable value, and `stop` is the request's own list.
      struct OptionFields
        # How much the model reasons.
        getter reasoning : Reasoning?
        # How long the prompt prefix stays cached.
        getter cache : CacheRetention?
        # The processing tier.
        getter service_tier : ServiceTier?
        # How long the answer should be.
        getter verbosity : Verbosity?
        # Whether several tool calls may come in one turn.
        getter parallel_tool_calls : Bool?
        # Nucleus sampling probability mass.
        getter top_p : Float64?
        # Sampling seed.
        getter seed : UInt64?
        # Stop sequences; empty means unset.
        getter stop : Array(String)

        def initialize(
          @reasoning : Reasoning? = nil,
          @cache : CacheRetention? = nil,
          @service_tier : ServiceTier? = nil,
          @verbosity : Verbosity? = nil,
          @parallel_tool_calls : Bool? = nil,
          @top_p : Float64? = nil,
          @seed : UInt64? = nil,
          stop : Array(String) = [] of String,
        )
          @stop = stop
        end

        # Which options are set, in `OptionMap` field order.
        def set : Array(Bool)
          [
            !@reasoning.nil?,
            !@cache.nil?,
            !@service_tier.nil?,
            !@verbosity.nil?,
            !@parallel_tool_calls.nil?,
            !@top_p.nil?,
            !@seed.nil?,
            !@stop.empty?,
          ]
        end
      end
    end
  end
end
