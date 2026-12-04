module Crig
  module Providers
    module OpenRouter
      enum DataCollection
        Allow
        Deny

        def self.default : self
          Allow
        end

        def to_wire : String
          to_s.downcase
        end

        def self.from_json_value(value : JSON::Any) : self
          parse(value.as_s)
        end
      end

      enum Quantization
        Int4
        Int8
        Fp16
        Bf16
        Fp32
        Fp8
        Unknown

        def to_wire : String
          case self
          in .int4?    then "int4"
          in .int8?    then "int8"
          in .fp16?    then "fp16"
          in .bf16?    then "bf16"
          in .fp32?    then "fp32"
          in .fp8?     then "fp8"
          in .unknown? then "unknown"
          end
        end

        def self.from_json_value(value : JSON::Any) : self
          parse(value.as_s)
        end
      end

      enum ProviderSortStrategy
        Price
        Throughput
        Latency

        def to_wire : String
          to_s.downcase
        end

        def self.from_json_value(value : JSON::Any) : self
          parse(value.as_s)
        end
      end

      enum SortPartition
        Model
        None

        def to_wire : String
          to_s.downcase
        end

        def self.from_json_value(value : JSON::Any) : self
          parse(value.as_s)
        end
      end

      struct ProviderSortConfig
        getter by : ProviderSortStrategy
        getter partition : SortPartition?

        def initialize(@by : ProviderSortStrategy, @partition : SortPartition? = nil)
        end

        def partition(partition : SortPartition) : self
          self.class.new(@by, partition)
        end

        def to_json_value : JSON::Any
          Crig::Providers::OpenAI.build_json_any do |json|
            json.object do
              json.field "by", @by.to_wire
              if partition = @partition
                json.field "partition", partition.to_wire
              end
            end
          end
        end

        def self.from_json_value(value : JSON::Any) : self
          hash = value.as_h
          new(
            ProviderSortStrategy.from_json_value(hash["by"]),
            hash["partition"]?.try { |entry| SortPartition.from_json_value(entry) },
          )
        end
      end

      struct ProviderSort
        enum Kind
          Simple
          Complex
        end

        getter kind : Kind
        getter strategy : ProviderSortStrategy?
        getter config : ProviderSortConfig?

        def initialize(@kind : Kind, @strategy : ProviderSortStrategy? = nil, @config : ProviderSortConfig? = nil)
        end

        def self.simple(strategy : ProviderSortStrategy) : self
          new(Kind::Simple, strategy: strategy)
        end

        def self.complex(config : ProviderSortConfig) : self
          new(Kind::Complex, config: config)
        end

        def self.from_json_value(value : JSON::Any) : self
          if strategy = value.as_s?
            simple(ProviderSortStrategy.parse(strategy))
          else
            complex(
              ProviderSortConfig.new(
                ProviderSortStrategy.parse(value["by"].as_s),
                value["partition"]?.try(&.as_s?).try { |entry| SortPartition.parse(entry) },
              )
            )
          end
        end

        def to_json_value : JSON::Any
          case @kind
          in .simple?
            JSON::Any.new((@strategy || raise "Missing provider sort strategy").to_wire)
          in .complex?
            (@config || raise "Missing provider sort config").to_json_value
          end
        end
      end

      struct PercentileThresholds
        getter p50 : Float64?
        getter p75 : Float64?
        getter p90 : Float64?
        getter p99 : Float64?

        def initialize(@p50 : Float64? = nil, @p75 : Float64? = nil, @p90 : Float64? = nil, @p99 : Float64? = nil)
        end

        def p50(value : Float64) : self
          self.class.new(value, @p75, @p90, @p99)
        end

        def p75(value : Float64) : self
          self.class.new(@p50, value, @p90, @p99)
        end

        def p90(value : Float64) : self
          self.class.new(@p50, @p75, value, @p99)
        end

        def p99(value : Float64) : self
          self.class.new(@p50, @p75, @p90, value)
        end

        def to_json_value : JSON::Any
          Crig::Providers::OpenAI.build_json_any do |json|
            json.object do
              json.field "p50", @p50 if @p50
              json.field "p75", @p75 if @p75
              json.field "p90", @p90 if @p90
              json.field "p99", @p99 if @p99
            end
          end
        end

        def self.from_json_value(value : JSON::Any) : self
          hash = value.as_h
          new(
            hash["p50"]?.try { |entry| json_number?(entry) },
            hash["p75"]?.try { |entry| json_number?(entry) },
            hash["p90"]?.try { |entry| json_number?(entry) },
            hash["p99"]?.try { |entry| json_number?(entry) },
          )
        end

        def self.json_number?(value : JSON::Any) : Float64?
          value.as_f? || value.as_i?.try(&.to_f)
        end
      end

      struct ThroughputThreshold
        enum Kind
          Simple
          Percentile
        end

        getter kind : Kind
        getter value : Float64?
        getter percentiles : PercentileThresholds?

        def initialize(@kind : Kind, @value : Float64? = nil, @percentiles : PercentileThresholds? = nil)
        end

        def self.simple(value : Float64) : self
          new(Kind::Simple, value: value)
        end

        def self.percentile(percentiles : PercentileThresholds) : self
          new(Kind::Percentile, percentiles: percentiles)
        end

        def to_json_value : JSON::Any
          @kind.simple? ? JSON::Any.new(@value || 0.0) : (@percentiles || PercentileThresholds.new).to_json_value
        end

        def self.from_json_value(value : JSON::Any) : self
          if simple = value.as_f?
            simple(simple)
          elsif integer = value.as_i?
            simple(integer.to_f)
          else
            percentile(PercentileThresholds.from_json_value(value))
          end
        end
      end

      struct LatencyThreshold
        enum Kind
          Simple
          Percentile
        end

        getter kind : Kind
        getter value : Float64?
        getter percentiles : PercentileThresholds?

        def initialize(@kind : Kind, @value : Float64? = nil, @percentiles : PercentileThresholds? = nil)
        end

        def self.simple(value : Float64) : self
          new(Kind::Simple, value: value)
        end

        def self.percentile(percentiles : PercentileThresholds) : self
          new(Kind::Percentile, percentiles: percentiles)
        end

        def to_json_value : JSON::Any
          @kind.simple? ? JSON::Any.new(@value || 0.0) : (@percentiles || PercentileThresholds.new).to_json_value
        end

        def self.from_json_value(value : JSON::Any) : self
          if simple = value.as_f?
            simple(simple)
          elsif integer = value.as_i?
            simple(integer.to_f)
          else
            percentile(PercentileThresholds.from_json_value(value))
          end
        end
      end

      struct MaxPrice
        getter prompt : Float64?
        getter completion : Float64?
        getter request : Float64?
        getter image : Float64?

        def initialize(@prompt : Float64? = nil, @completion : Float64? = nil, @request : Float64? = nil, @image : Float64? = nil)
        end

        def prompt(price : Float64) : self
          self.class.new(price, @completion, @request, @image)
        end

        def completion(price : Float64) : self
          self.class.new(@prompt, price, @request, @image)
        end

        def request(price : Float64) : self
          self.class.new(@prompt, @completion, price, @image)
        end

        def image(price : Float64) : self
          self.class.new(@prompt, @completion, @request, price)
        end

        def to_json_value : JSON::Any
          Crig::Providers::OpenAI.build_json_any do |json|
            json.object do
              json.field "prompt", @prompt if @prompt
              json.field "completion", @completion if @completion
              json.field "request", @request if @request
              json.field "image", @image if @image
            end
          end
        end

        def self.from_json_value(value : JSON::Any) : self
          hash = value.as_h
          new(
            hash["prompt"]?.try { |entry| PercentileThresholds.json_number?(entry) },
            hash["completion"]?.try { |entry| PercentileThresholds.json_number?(entry) },
            hash["request"]?.try { |entry| PercentileThresholds.json_number?(entry) },
            hash["image"]?.try { |entry| PercentileThresholds.json_number?(entry) },
          )
        end
      end

      struct ProviderPreferences
        getter order : Array(String)?
        getter only : Array(String)?
        getter ignore : Array(String)?
        getter allow_fallbacks : Bool?
        getter require_parameters : Bool?
        getter data_collection : DataCollection?
        getter zdr : Bool?
        getter sort : ProviderSort?
        getter preferred_min_throughput : ThroughputThreshold?
        getter preferred_max_latency : LatencyThreshold?
        getter max_price : MaxPrice?
        getter quantizations : Array(Quantization)?

        def initialize(
          @order : Array(String)? = nil,
          @only : Array(String)? = nil,
          @ignore : Array(String)? = nil,
          @allow_fallbacks : Bool? = nil,
          @require_parameters : Bool? = nil,
          @data_collection : DataCollection? = nil,
          @zdr : Bool? = nil,
          @sort : ProviderSort? = nil,
          @preferred_min_throughput : ThroughputThreshold? = nil,
          @preferred_max_latency : LatencyThreshold? = nil,
          @max_price : MaxPrice? = nil,
          @quantizations : Array(Quantization)? = nil,
        )
        end

        def order(providers : Enumerable(String)) : self
          self.class.new(providers.to_a, @only, @ignore, @allow_fallbacks, @require_parameters, @data_collection, @zdr, @sort, @preferred_min_throughput, @preferred_max_latency, @max_price, @quantizations)
        end

        def only(providers : Enumerable(String)) : self
          self.class.new(@order, providers.to_a, @ignore, @allow_fallbacks, @require_parameters, @data_collection, @zdr, @sort, @preferred_min_throughput, @preferred_max_latency, @max_price, @quantizations)
        end

        def ignore(providers : Enumerable(String)) : self
          self.class.new(@order, @only, providers.to_a, @allow_fallbacks, @require_parameters, @data_collection, @zdr, @sort, @preferred_min_throughput, @preferred_max_latency, @max_price, @quantizations)
        end

        def allow_fallbacks(allow : Bool) : self
          self.class.new(@order, @only, @ignore, allow, @require_parameters, @data_collection, @zdr, @sort, @preferred_min_throughput, @preferred_max_latency, @max_price, @quantizations)
        end

        def require_parameters(required : Bool) : self
          self.class.new(@order, @only, @ignore, @allow_fallbacks, required, @data_collection, @zdr, @sort, @preferred_min_throughput, @preferred_max_latency, @max_price, @quantizations)
        end

        def data_collection(policy : DataCollection) : self
          self.class.new(@order, @only, @ignore, @allow_fallbacks, @require_parameters, policy, @zdr, @sort, @preferred_min_throughput, @preferred_max_latency, @max_price, @quantizations)
        end

        def zdr(enable : Bool) : self
          self.class.new(@order, @only, @ignore, @allow_fallbacks, @require_parameters, @data_collection, enable, @sort, @preferred_min_throughput, @preferred_max_latency, @max_price, @quantizations)
        end

        def sort(sort : ProviderSortStrategy | ProviderSortConfig | ProviderSort) : self
          value = case sort
                  in ProviderSortStrategy then ProviderSort.simple(sort)
                  in ProviderSortConfig   then ProviderSort.complex(sort)
                  in ProviderSort         then sort
                  end
          self.class.new(@order, @only, @ignore, @allow_fallbacks, @require_parameters, @data_collection, @zdr, value, @preferred_min_throughput, @preferred_max_latency, @max_price, @quantizations)
        end

        def preferred_min_throughput(threshold : ThroughputThreshold) : self
          self.class.new(@order, @only, @ignore, @allow_fallbacks, @require_parameters, @data_collection, @zdr, @sort, threshold, @preferred_max_latency, @max_price, @quantizations)
        end

        def preferred_max_latency(threshold : LatencyThreshold) : self
          self.class.new(@order, @only, @ignore, @allow_fallbacks, @require_parameters, @data_collection, @zdr, @sort, @preferred_min_throughput, threshold, @max_price, @quantizations)
        end

        def max_price(price : MaxPrice) : self
          self.class.new(@order, @only, @ignore, @allow_fallbacks, @require_parameters, @data_collection, @zdr, @sort, @preferred_min_throughput, @preferred_max_latency, price, @quantizations)
        end

        def quantizations(values : Enumerable(Quantization)) : self
          self.class.new(@order, @only, @ignore, @allow_fallbacks, @require_parameters, @data_collection, @zdr, @sort, @preferred_min_throughput, @preferred_max_latency, @max_price, values.to_a)
        end

        def cheapest : self
          sort(ProviderSortStrategy::Price)
        end

        # The bare preferences object — upstream's `Serialize` derive, which
        # omits every unset field. A host storing preferences writes this;
        # `#to_json_value` is upstream's `to_json()` and wraps it under
        # `provider` for `additional_params`.
        # ameba:disable Metrics/CyclomaticComplexity
        def to_provider_json : JSON::Any
          Crig::Providers::OpenAI.build_json_any do |json|
            json.object do
              json.field "order" { json.array { @order.try(&.each { |value| json.string(value) }) } } if @order
              json.field "only" { json.array { @only.try(&.each { |value| json.string(value) }) } } if @only
              json.field "ignore" { json.array { @ignore.try(&.each { |value| json.string(value) }) } } if @ignore
              json.field "allow_fallbacks", @allow_fallbacks unless @allow_fallbacks.nil?
              json.field "require_parameters", @require_parameters unless @require_parameters.nil?
              if data_collection = @data_collection
                json.field "data_collection", data_collection.to_wire
              end
              json.field "zdr", @zdr unless @zdr.nil?
              if sort = @sort
                json.field "sort" { sort.to_json_value.to_json(json) }
              end
              if threshold = @preferred_min_throughput
                json.field "preferred_min_throughput" { threshold.to_json_value.to_json(json) }
              end
              if threshold = @preferred_max_latency
                json.field "preferred_max_latency" { threshold.to_json_value.to_json(json) }
              end
              if max_price = @max_price
                json.field "max_price" { max_price.to_json_value.to_json(json) }
              end
              if quantizations = @quantizations
                json.field "quantizations" do
                  json.array { quantizations.each { |value| json.string(value.to_wire) } }
                end
              end
            end
          end
        end

        # ameba:enable Metrics/CyclomaticComplexity

        # Upstream's `to_json()`: the preferences under the `provider` key that
        # `additional_params` takes.
        def to_json_value : JSON::Any
          JSON.parse(%({"provider":#{to_provider_json.to_json}}))
        end

        def self.from_json_value(value : JSON::Any) : self
          hash = value.as_h
          new(
            hash["order"]?.try(&.as_a.map(&.as_s)),
            hash["only"]?.try(&.as_a.map(&.as_s)),
            hash["ignore"]?.try(&.as_a.map(&.as_s)),
            hash["allow_fallbacks"]?.try(&.as_bool),
            hash["require_parameters"]?.try(&.as_bool),
            hash["data_collection"]?.try { |entry| DataCollection.from_json_value(entry) },
            hash["zdr"]?.try(&.as_bool),
            hash["sort"]?.try { |entry| ProviderSort.from_json_value(entry) },
            hash["preferred_min_throughput"]?.try { |entry| ThroughputThreshold.from_json_value(entry) },
            hash["preferred_max_latency"]?.try { |entry| LatencyThreshold.from_json_value(entry) },
            hash["max_price"]?.try { |entry| MaxPrice.from_json_value(entry) },
            hash["quantizations"]?.try(&.as_a.map { |entry| Quantization.from_json_value(entry) }),
          )
        end

        def self.from_json(value : String) : self
          from_json_value(JSON.parse(value))
        end
        # ameba:enable Metrics/CyclomaticComplexity
      end
    end
  end
end
