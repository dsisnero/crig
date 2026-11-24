module Crig
  module Completion
    module Options
      # Provider-neutral generation knobs for one request (upstream
      # `GenerationOptions`, v0.44 #2750). They hold only what
      # `CompletionRequest` has no field for, so `temperature`, `max_tokens`,
      # `tool_choice` and `output_schema` stay on the request.
      #
      # An unset field leaves the provider's default, and a set field is always
      # distinguishable from an unset one: `nil` is *not* "the default". A field
      # the wire or model cannot honour is reported through
      # `#unsupported_policy`, never silently dropped.
      #
      # This is the reusable value — build it once and hand it to an agent,
      # overlay a run's on an agent's (`#overlay`), or store it serialized with a
      # request. Its stored form is upstream's: every option as a field, `null`
      # when unset, `stop` and `on_unsupported` omitted when they are unset.
      #
      # Upstream marks the struct `#[non_exhaustive]`; Crystal cannot, so adding a
      # field is a breaking change for a caller that destructures it explicitly
      # (`spec/crig/completion/generation_options_spec.cr` pins the field set).
      struct GenerationOptions
        # How much the model reasons before answering.
        getter reasoning : Reasoning?
        # How long the provider keeps the prompt prefix cached.
        getter cache : CacheRetention?
        # The processing tier the request asks for.
        getter service_tier : ServiceTier?
        # How long the answer should be.
        getter verbosity : Verbosity?
        # Whether the model may call several tools in one turn.
        getter parallel_tool_calls : Bool?
        # Nucleus sampling probability mass.
        getter top_p : Float64?
        # Sampling seed, for providers that offer best-effort determinism.
        getter seed : UInt64?
        # Sequences that end generation. Empty means none.
        getter stop : Array(String)
        # What happens to an option the wire or model cannot honour. `nil` leaves
        # the policy unset, which acts as `OnUnsupported::Error`
        # (`#unsupported_policy`); a set policy counts as setting an option.
        getter on_unsupported : OnUnsupported?

        def initialize(
          @reasoning : Reasoning? = nil,
          @cache : CacheRetention? = nil,
          @service_tier : ServiceTier? = nil,
          @verbosity : Verbosity? = nil,
          @parallel_tool_calls : Bool? = nil,
          @top_p : Float64? = nil,
          @seed : UInt64? = nil,
          stop : Array(String) = [] of String,
          @on_unsupported : OnUnsupported? = nil,
        )
          @stop = stop.dup
        end

        # Whether every field holds its default: no option set, and no policy set.
        # A request whose options are default is not checked against its model's
        # catalog rules; setting any field, the policy included, turns the checks
        # on.
        def default? : Bool
          @reasoning.nil? && @cache.nil? && @service_tier.nil? && @verbosity.nil? &&
            @parallel_tool_calls.nil? && @top_p.nil? && @seed.nil? && @stop.empty? &&
            @on_unsupported.nil?
        end

        # The policy in effect: the one set, or `OnUnsupported::Error`.
        def unsupported_policy : OnUnsupported
          @on_unsupported || OnUnsupported::Error
        end

        # Set the reasoning level or budget.
        def reasoning(value : Reasoning | Effort) : self
          replace(reasoning: value.is_a?(Effort) ? Reasoning.effort(value) : value)
        end

        # Set the cache retention.
        def cache(value : CacheRetention) : self
          replace(cache: value)
        end

        # Set the service tier.
        def service_tier(value : ServiceTier) : self
          replace(service_tier: value)
        end

        # Set the answer verbosity.
        def verbosity(value : Verbosity) : self
          replace(verbosity: value)
        end

        # Allow or forbid several tool calls in one turn.
        def parallel_tool_calls(value : Bool) : self
          replace(parallel_tool_calls: value)
        end

        # Set the nucleus sampling probability mass.
        def top_p(value : Float64) : self
          replace(top_p: value)
        end

        # Set the sampling seed.
        def seed(value : UInt64) : self
          replace(seed: value)
        end

        # Replace the stop sequences.
        def stop(values : Enumerable(String)) : self
          replace(stop: values.to_a)
        end

        # Set what happens to an option the wire or model cannot honour.
        def on_unsupported(policy : OnUnsupported) : self
          replace(on_unsupported: policy)
        end

        # Every option but the policy, as a wire maps it (upstream
        # `#fields`): the values a wire reads, with the policy left out because a
        # wire answers about options, not about what happens to a refusal.
        def fields : OptionFields
          OptionFields.new(
            @reasoning,
            @cache,
            @service_tier,
            @verbosity,
            @parallel_tool_calls,
            @top_p,
            @seed,
            @stop,
          )
        end

        # `self` with every field `over` sets put on top: a set option, a
        # non-empty `stop` list, a set `on_unsupported` (so a run can restore
        # `Error` over an agent's `Ignore`). Every other field keeps `self`'s
        # value.
        def overlay(over : GenerationOptions) : self
          self.class.new(
            over.reasoning || @reasoning,
            over.cache || @cache,
            over.service_tier || @service_tier,
            over.verbosity || @verbosity,
            over.parallel_tool_calls.nil? ? @parallel_tool_calls : over.parallel_tool_calls,
            over.top_p || @top_p,
            over.seed || @seed,
            over.stop.empty? ? @stop : over.stop,
            over.on_unsupported || @on_unsupported,
          )
        end

        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "reasoning", @reasoning
            json.field "cache", @cache
            json.field "service_tier", @service_tier
            json.field "verbosity", @verbosity
            json.field "parallel_tool_calls", @parallel_tool_calls
            json.field "top_p", @top_p
            json.field "seed", @seed
            json.field "stop", @stop unless @stop.empty?
            json.field "on_unsupported", @on_unsupported if @on_unsupported
          end
        end

        # Every field is optional when read, as upstream's `#[serde(default)]`
        # makes them, and an explicit `null` reads as unset.
        def self.new(pull : JSON::PullParser) : self
          from_value(JSON::Any.new(pull))
        end

        def self.from_json(string : String) : self
          from_value(JSON.parse(string))
        end

        private def self.from_value(value : JSON::Any) : self
          object = value.as_h? || raise JSON::ParseException.new("Generation options must be a JSON object", 0, 0)
          stop = field(object, "stop").try(&.as_a?).try(&.compact_map(&.as_s?)) || [] of String
          new(
            reasoning: field(object, "reasoning").try { |reasoning| Reasoning.from_json(reasoning.to_json) },
            cache: field(object, "cache").try(&.as_s?).try { |word| CacheRetention.from_wire(word) },
            service_tier: field(object, "service_tier").try(&.as_s?).try { |word| ServiceTier.from_wire(word) },
            verbosity: field(object, "verbosity").try(&.as_s?).try { |word| Verbosity.from_wire(word) },
            parallel_tool_calls: field(object, "parallel_tool_calls").try(&.as_bool?),
            top_p: field(object, "top_p").try(&.as_f?),
            seed: field(object, "seed").try(&.as_i64?).try(&.to_u64),
            stop: stop,
            on_unsupported: field(object, "on_unsupported").try(&.as_s?).try { |word| OnUnsupported.from_wire(word) },
          )
        end

        # A stated field, or nil when it is absent or an explicit `null` (which
        # the stored shape writes for every unset option).
        private def self.field(object : Hash(String, JSON::Any), name : String) : JSON::Any?
          value = object[name]?
          return if value.nil? || value.raw.nil?

          value
        end

        # This value with `field` replaced; the rest keep their own value.
        private def replace(
          reasoning : Reasoning? = @reasoning,
          cache : CacheRetention? = @cache,
          service_tier : ServiceTier? = @service_tier,
          verbosity : Verbosity? = @verbosity,
          parallel_tool_calls : Bool? = @parallel_tool_calls,
          top_p : Float64? = @top_p,
          seed : UInt64? = @seed,
          stop : Array(String) = @stop,
          on_unsupported : OnUnsupported? = @on_unsupported,
        ) : self
          self.class.new(
            reasoning,
            cache,
            service_tier,
            verbosity,
            parallel_tool_calls,
            top_p,
            seed,
            stop,
            on_unsupported,
          )
        end
      end
    end
  end
end
