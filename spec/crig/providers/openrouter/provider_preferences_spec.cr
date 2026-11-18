require "../../../spec_helper"

# OpenRouter's request-side routing preferences (upstream
# `providers/openrouter/completion.rs`, ported from
# `providers/openrouter/completion/tests.rs`). One cell per upstream test, named
# after it, because the re-base lost the evidence when the old spec monolith was
# split and a single lumped cell cannot be cited by a ledger row.
#
# The surface has **two** serializations and they are not interchangeable:
# upstream's `Serialize` derive is the bare preferences object, and its
# `to_json()` is that object under a `provider` key (the shape
# `additional_params` takes). The port states both: `#to_provider_json` is the
# bare one, `#to_json_value` the wrapper.
private alias Prefs = Crig::Providers::OpenRouter::ProviderPreferences
private alias Sort = Crig::Providers::OpenRouter::ProviderSort
private alias SortConfig = Crig::Providers::OpenRouter::ProviderSortConfig
private alias SortStrategy = Crig::Providers::OpenRouter::ProviderSortStrategy
private alias Partition = Crig::Providers::OpenRouter::SortPartition
private alias DataPolicy = Crig::Providers::OpenRouter::DataCollection
private alias Quant = Crig::Providers::OpenRouter::Quantization
private alias Percentiles = Crig::Providers::OpenRouter::PercentileThresholds
private alias Throughput = Crig::Providers::OpenRouter::ThroughputThreshold
private alias Latency = Crig::Providers::OpenRouter::LatencyThreshold
private alias Price = Crig::Providers::OpenRouter::MaxPrice

# The `provider` object `to_json()` wraps: every `test_provider_preferences_*`
# cell reads this, the way upstream reads `json["provider"]`.
private def provider_object(prefs : Prefs) : JSON::Any
  prefs.to_json_value["provider"]
end

describe "OpenRouter's routing preferences (upstream `completion/tests.rs`)" do
  # upstream `test_data_collection_serialization`
  it "writes each data-collection policy as its lowercase word" do
    DataPolicy::Allow.to_wire.should eq("allow")
    DataPolicy::Deny.to_wire.should eq("deny")
  end

  # upstream `test_data_collection_default`
  it "defaults data collection to allow" do
    DataPolicy.default.should eq(DataPolicy::Allow)
  end

  # upstream `test_quantization_serialization`
  it "writes every quantization level as its lowercase word" do
    [
      {Quant::Int4, "int4"},
      {Quant::Int8, "int8"},
      {Quant::Fp16, "fp16"},
      {Quant::Bf16, "bf16"},
      {Quant::Fp32, "fp32"},
      {Quant::Fp8, "fp8"},
      {Quant::Unknown, "unknown"},
    ].each { |(level, wire)| level.to_wire.should eq(wire) }
  end

  # upstream `test_provider_sort_strategy_serialization`
  it "writes every sort strategy as its lowercase word" do
    SortStrategy::Price.to_wire.should eq("price")
    SortStrategy::Throughput.to_wire.should eq("throughput")
    SortStrategy::Latency.to_wire.should eq("latency")
  end

  # upstream `test_sort_partition_serialization`
  it "writes every partition as its lowercase word" do
    Partition::Model.to_wire.should eq("model")
    Partition::None.to_wire.should eq("none")
  end

  # upstream `test_provider_sort_simple`
  it "writes a simple sort as a bare string" do
    Sort.simple(SortStrategy::Latency).to_json_value.as_s.should eq("latency")
  end

  # upstream `test_provider_sort_complex`
  it "writes a complex sort as an object carrying its partition" do
    sort = Sort.complex(SortConfig.new(SortStrategy::Price).partition(Partition::None))

    sort.to_json_value["by"].as_s.should eq("price")
    sort.to_json_value["partition"].as_s.should eq("none")
  end

  # upstream `test_provider_sort_complex_without_partition`
  it "omits a complex sort's partition when none was set" do
    sort = Sort.complex(SortConfig.new(SortStrategy::Throughput))

    sort.to_json_value["by"].as_s.should eq("throughput")
    sort.to_json_value["partition"]?.should be_nil
  end

  # upstream `test_provider_sort_from_strategy`
  it "wraps a strategy as a simple sort" do
    Prefs.new.sort(SortStrategy::Price).sort.should eq(
      Sort.simple(SortStrategy::Price)
    )
  end

  # upstream `test_provider_sort_from_config`
  it "wraps a sort config as a complex sort" do
    config = SortConfig.new(SortStrategy::Latency)

    sort = Prefs.new.sort(config).sort.not_nil!
    sort.kind.complex?.should be_true
    sort.config.not_nil!.by.should eq(SortStrategy::Latency)
  end

  # upstream `cheapest` (upstream ships no cell for it: it is the one-line
  # convenience for `sort(Price)`)
  it "sorts by price through its convenience helper" do
    prefs = Prefs.new.cheapest

    prefs.sort.should eq(Sort.simple(SortStrategy::Price))
    provider_object(prefs)["sort"].as_s.should eq("price")
  end

  # upstream `test_percentile_thresholds_builder`
  it "builds percentile thresholds one percentile at a time" do
    thresholds = Percentiles.new.p50(10.0).p75(25.0).p90(50.0).p99(100.0)

    thresholds.p50.should eq(10.0)
    thresholds.p75.should eq(25.0)
    thresholds.p90.should eq(50.0)
    thresholds.p99.should eq(100.0)
  end

  # upstream `test_percentile_thresholds_default`
  it "leaves an empty percentile set unreported" do
    thresholds = Percentiles.new

    thresholds.p50.should be_nil
    thresholds.p75.should be_nil
    thresholds.p90.should be_nil
    thresholds.p99.should be_nil
    thresholds.to_json_value.as_h.should be_empty
  end

  # upstream `test_throughput_threshold_simple`
  it "writes a simple throughput threshold as a bare number" do
    Throughput.simple(50.0).to_json_value.as_f.should eq(50.0)
  end

  # upstream `test_throughput_threshold_percentile`
  it "writes a percentile throughput threshold as an object" do
    Throughput.percentile(Percentiles.new.p90(50.0)).to_json_value["p90"].as_f.should eq(50.0)
  end

  # upstream `test_latency_threshold_simple`
  it "writes a simple latency threshold as a bare number" do
    Latency.simple(0.5).to_json_value.as_f.should eq(0.5)
  end

  # upstream `test_latency_threshold_percentile`
  it "writes a percentile latency threshold as an object" do
    threshold = Latency.percentile(Percentiles.new.p50(0.1).p99(1.0))

    threshold.to_json_value["p50"].as_f.should eq(0.1)
    threshold.to_json_value["p99"].as_f.should eq(1.0)
  end

  # upstream `test_max_price_builder`
  it "builds a price ceiling field by field, leaving the rest unset" do
    price = Price.new.prompt(0.001).completion(0.002)

    price.prompt.should eq(0.001)
    price.completion.should eq(0.002)
    price.request.should be_nil
    price.image.should be_nil
  end

  # upstream `test_max_price_all_fields`
  it "writes every price ceiling field" do
    json = Price.new.prompt(0.001).completion(0.002).request(0.01).image(0.05).to_json_value

    json["prompt"].as_f.should eq(0.001)
    json["completion"].as_f.should eq(0.002)
    json["request"].as_f.should eq(0.01)
    json["image"].as_f.should eq(0.05)
  end

  # upstream `test_max_price_default`
  it "leaves every price ceiling field unset by default" do
    price = Price.new

    price.prompt.should be_nil
    price.completion.should be_nil
    price.request.should be_nil
    price.image.should be_nil
    price.to_json_value.as_h.should be_empty
  end

  # upstream `test_provider_preferences_default`
  it "leaves every preference unset by default" do
    prefs = Prefs.new

    prefs.order.should be_nil
    prefs.only.should be_nil
    prefs.ignore.should be_nil
    prefs.allow_fallbacks.should be_nil
    prefs.require_parameters.should be_nil
    prefs.data_collection.should be_nil
    prefs.zdr.should be_nil
    prefs.sort.should be_nil
    prefs.preferred_min_throughput.should be_nil
    prefs.preferred_max_latency.should be_nil
    prefs.max_price.should be_nil
    prefs.quantizations.should be_nil
  end

  # upstream `test_provider_preferences_order_with_fallbacks`
  it "writes an order list beside its fallback switch" do
    provider = provider_object(Prefs.new.order(["anthropic", "openai"]).allow_fallbacks(true))

    provider["order"].as_a.map(&.as_s).should eq(["anthropic", "openai"])
    provider["allow_fallbacks"].as_bool.should be_true
  end

  # upstream `test_provider_preferences_only_allowlist`
  it "writes a hard allowlist beside a refused fallback" do
    provider = provider_object(Prefs.new.only(["azure", "together"]).allow_fallbacks(false))

    provider["only"].as_a.map(&.as_s).should eq(["azure", "together"])
    provider["allow_fallbacks"].as_bool.should be_false
  end

  # upstream `test_provider_preferences_ignore`
  it "writes a blocklist" do
    provider_object(Prefs.new.ignore(["deepinfra"]))["ignore"].as_a.map(&.as_s).should eq(["deepinfra"])
  end

  # upstream `test_provider_preferences_sort_latency`
  it "writes a latency sort as a bare string" do
    provider_object(Prefs.new.sort(SortStrategy::Latency))["sort"].as_s.should eq("latency")
  end

  # upstream `test_provider_preferences_price_with_throughput`
  it "writes a price sort beside a percentile throughput floor" do
    provider = provider_object(
      Prefs.new
        .sort(SortStrategy::Price)
        .preferred_min_throughput(Throughput.percentile(Percentiles.new.p90(50.0)))
    )

    provider["sort"].as_s.should eq("price")
    provider["preferred_min_throughput"]["p90"].as_f.should eq(50.0)
  end

  # upstream `test_provider_preferences_require_parameters`
  it "writes the parameter-support requirement" do
    provider_object(Prefs.new.require_parameters(true))["require_parameters"].as_bool.should be_true
  end

  # upstream `test_provider_preferences_data_policy_and_zdr`
  it "writes the data-retention policy beside its switch" do
    provider = provider_object(Prefs.new.data_collection(DataPolicy::Deny).zdr(true))

    provider["data_collection"].as_s.should eq("deny")
    provider["zdr"].as_bool.should be_true
  end

  # upstream `test_provider_preferences_quantizations`
  it "writes quantization levels in order" do
    provider = provider_object(Prefs.new.quantizations([Quant::Int8, Quant::Fp16]))

    provider["quantizations"].as_a.map(&.as_s).should eq(["int8", "fp16"])
  end

  # upstream `test_provider_preferences_serialization_skips_none`
  #
  # Upstream has two serializations: the `Serialize` derive, which is the bare
  # preferences object (this cell), and `to_json()`, which wraps it under
  # `provider` (every other cell here). Both are covered because a host may
  # store either.
  it "omits every unset field from the bare preferences object" do
    bare = Prefs.new.sort(SortStrategy::Price).to_provider_json

    bare["sort"].as_s.should eq("price")
    bare["order"]?.should be_nil
    bare["only"]?.should be_nil
    bare["ignore"]?.should be_nil
    bare["zdr"]?.should be_nil
  end

  # upstream `test_provider_preferences_deserialization`
  it "decodes every preference a reply may state" do
    prefs = Prefs.from_json(%({
      "order": ["anthropic", "openai"],
      "sort": "throughput",
      "data_collection": "deny",
      "zdr": true,
      "quantizations": ["int8", "fp16"]
    }))

    prefs.order.should eq(["anthropic", "openai"])
    prefs.sort.should eq(Sort.simple(SortStrategy::Throughput))
    prefs.data_collection.should eq(DataPolicy::Deny)
    prefs.zdr.should eq(true)
    prefs.quantizations.should eq([Quant::Int8, Quant::Fp16])
  end

  # upstream `test_provider_preferences_deserialization_complex_sort`
  it "decodes a complex sort as an object" do
    sort = Prefs.from_json(%({"sort":{"by":"latency","partition":"model"}})).sort.not_nil!

    sort.kind.complex?.should be_true
    sort.config.not_nil!.by.should eq(SortStrategy::Latency)
    sort.config.not_nil!.partition.should eq(Partition::Model)
  end

  # upstream `test_provider_preferences_full_integration`
  it "keeps every preference it was given in one payload" do
    value = Prefs.new
      .order(["anthropic", "openai"])
      .only(["anthropic", "openai", "google"])
      .sort(SortStrategy::Throughput)
      .data_collection(DataPolicy::Deny)
      .zdr(true)
      .quantizations([Quant::Int8])
      .allow_fallbacks(false)
      .to_json_value

    value["provider"]?.should_not be_nil
    provider = value["provider"]
    provider["order"].as_a.map(&.as_s).should eq(["anthropic", "openai"])
    provider["only"].as_a.map(&.as_s).should eq(["anthropic", "openai", "google"])
    provider["sort"].as_s.should eq("throughput")
    provider["data_collection"].as_s.should eq("deny")
    provider["zdr"].as_bool.should be_true
    provider["quantizations"].as_a.map(&.as_s).should eq(["int8"])
    provider["allow_fallbacks"].as_bool.should be_false
  end

  # upstream `test_provider_preferences_max_price`
  it "writes a price ceiling under the provider object" do
    provider = provider_object(Prefs.new.max_price(Price.new.prompt(0.001).completion(0.002)))

    provider["max_price"]["prompt"].as_f.should eq(0.001)
    provider["max_price"]["completion"].as_f.should eq(0.002)
  end

  # upstream `test_provider_preferences_preferred_max_latency`
  it "writes a simple latency ceiling as a bare number" do
    provider = provider_object(Prefs.new.preferred_max_latency(Latency.simple(0.5)))

    provider["preferred_max_latency"].as_f.should eq(0.5)
  end

  # upstream `test_provider_preferences_empty_arrays`
  it "keeps an explicitly empty list as an empty array" do
    provider = provider_object(Prefs.new.order([] of String).quantizations([] of Quant))

    provider["order"].as_a.should be_empty
    provider["quantizations"].as_a.should be_empty
  end
end
