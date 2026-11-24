module Crig
  module Completion
    module Options
      # One `Mapping` per option, by field name (upstream `OptionMap`, v0.44
      # #2750). Its constructor takes every field with no default, so a wire
      # writes all eight answers and a new option fails to compile in each one
      # until it answers for it.
      struct OptionMap
        getter reasoning : Mapping
        getter cache : Mapping
        getter service_tier : Mapping
        getter verbosity : Mapping
        getter parallel_tool_calls : Mapping
        getter top_p : Mapping
        getter seed : Mapping
        getter stop : Mapping

        def initialize(
          @reasoning : Mapping,
          @cache : Mapping,
          @service_tier : Mapping,
          @verbosity : Mapping,
          @parallel_tool_calls : Mapping,
          @top_p : Mapping,
          @seed : Mapping,
          @stop : Mapping,
        )
        end

        # Every option's name and answer, in field order: the order the one merge
        # and its refusal check walk.
        def slots : Array(Tuple(String, Mapping))
          [
            {"reasoning", @reasoning},
            {"cache", @cache},
            {"service_tier", @service_tier},
            {"verbosity", @verbosity},
            {"parallel_tool_calls", @parallel_tool_calls},
            {"top_p", @top_p},
            {"seed", @seed},
            {"stop", @stop},
          ]
        end
      end
    end
  end
end
