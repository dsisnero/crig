module Crig
  module Completion
    module Options
      # A completion wire's answers to a request's generation options (upstream
      # `ReplayTarget::map_options`, v0.44 #2750): one `Mapping` per option, so
      # no option can be dropped without a decision that says so.
      #
      # Upstream's trait has no default, so a wire that omits the method does not
      # compile. Crystal states the same with `abstract def`: a wire that
      # includes this module fails to compile until it answers, and `OptionMap`'s
      # constructor refuses a partial answer. `spec/crig/completion/option_mapper_spec.cr`
      # walks the registered completion wires, so a new wire cannot skip the
      # include.
      module Mapper
        # How this wire answers each option of `request`, whose resolved model an
        # answer may depend on. An unset option must answer `Mapping.nothing`:
        # wrap each answer in `Mapping.of` (`Mapping.of_stop` for `stop`), because
        # anything else for an unset option fails every request.
        abstract def map_options(
          request : Crig::Completion::Request::CompletionRequest,
          fields : OptionFields,
        ) : OptionMap

        # The wire as it reports itself. The merge names the wire in a refusal,
        # and reads its model when a request overrides none.
        abstract def describe : Crig::Wire::Descriptor

        # Every set option refused, for a wire whose typed mapping has not landed
        # yet: a set option that disappears silently is worse than a loud refusal
        # (Guarantee 1), and the provider phase that owns the wire replaces these
        # answers with its real ones (`plans/v44.md` Phases 8–11). An unset option
        # answers `nothing`, so a request that sets no option is unaffected.
        protected def refuse_unmapped_options(fields : OptionFields, provider : String) : OptionMap
          OptionMap.new(
            refuse(fields.reasoning, provider, "reasoning"),
            refuse(fields.cache, provider, "cache"),
            refuse(fields.service_tier, provider, "service_tier"),
            refuse(fields.verbosity, provider, "verbosity"),
            refuse(fields.parallel_tool_calls, provider, "parallel_tool_calls"),
            refuse(fields.top_p, provider, "top_p"),
            refuse(fields.seed, provider, "seed"),
            stop_refusal(fields.stop, provider),
          )
        end

        private def refuse(value, provider : String, option : String) : Mapping
          Mapping.of(value) { |_| Mapping.unsupported("#{provider} does not map `#{option}`") }
        end

        private def stop_refusal(stop : Array(String), provider : String) : Mapping
          Mapping.of_stop(stop) { |_| Mapping.unsupported("#{provider} does not map `stop`") }
        end
      end
    end
  end
end
