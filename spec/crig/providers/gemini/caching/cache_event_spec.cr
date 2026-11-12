require "../../../../spec_helper"

# Something that happened to a cache (upstream `caching::CacheEvent`, #2628).
# Upstream derives serde on it, so a host can log a run or store its events: an
# externally tagged enum, where the variant name is the only key and the fields
# keep their snake_case serde names.
private def cache_event_created : Crig::Providers::Gemini::Caching::CacheEvent
  Crig::Providers::Gemini::Caching::CacheEvent.created(
    name: "cachedContents/one",
    tokens: 900_u64,
    estimated: 1_000_u64,
    covers: 1,
    ttl_secs: 3_600_u64,
    at: 1_700_u64,
  )
end

describe Crig::Providers::Gemini::Caching::CacheEvent do
  it "writes each kind the way the derive does" do
    [
      {cache_event_created, %({"Created":{"name":"cachedContents/one","tokens":900,"estimated":1000,"covers":1,"ttl_secs":3600,"at":1700}})},
      {Crig::Providers::Gemini::Caching::CacheEvent.retired("cachedContents/one", 1_700_u64),
       %({"Retired":{"name":"cachedContents/one","at":1700}})},
      {Crig::Providers::Gemini::Caching::CacheEvent.lost("cachedContents/one", 1_700_u64),
       %({"Lost":{"name":"cachedContents/one","at":1700}})},
      {Crig::Providers::Gemini::Caching::CacheEvent.extended("cachedContents/one", 5_300_u64, 1_700_u64),
       %({"Extended":{"name":"cachedContents/one","expires_at":5300,"at":1700}})},
      {Crig::Providers::Gemini::Caching::CacheEvent.create_failed(429, "quota", 1_700_u64),
       %({"CreateFailed":{"status":429,"message":"quota","at":1700}})},
      # A failure with no status still carries the key: an absent `Option` is
      # written as null, not skipped.
      {Crig::Providers::Gemini::Caching::CacheEvent.create_failed(nil, "quota", 1_700_u64),
       %({"CreateFailed":{"status":null,"message":"quota","at":1700}})},
    ].each do |(event, json)|
      event.to_json.should eq(json)
    end
  end

  it "reads back every event it wrote" do
    events = [
      cache_event_created,
      Crig::Providers::Gemini::Caching::CacheEvent.retired("cachedContents/one", 1_700_u64),
      Crig::Providers::Gemini::Caching::CacheEvent.lost("cachedContents/one", 1_700_u64),
      Crig::Providers::Gemini::Caching::CacheEvent.extended("cachedContents/one", 5_300_u64, 1_700_u64),
      Crig::Providers::Gemini::Caching::CacheEvent.create_failed(429, "quota", 1_700_u64),
      Crig::Providers::Gemini::Caching::CacheEvent.create_failed(nil, "quota", 1_700_u64),
    ]

    events.each do |event|
      Crig::Providers::Gemini::Caching::CacheEvent.from_json(event.to_json).to_json.should eq(
        event.to_json,
      )
    end

    restored = Crig::Providers::Gemini::Caching::CacheEvent.from_json(cache_event_created.to_json)
    restored.kind.created?.should be_true
    restored.name.should eq("cachedContents/one")
    restored.tokens.should eq(900_u64)
    restored.estimated.should eq(1_000_u64)
    restored.covers.should eq(1)
    restored.ttl_secs.should eq(3_600_u64)
    restored.at.should eq(1_700_u64)
  end

  it "refuses a kind it does not know" do
    expect_raises(JSON::ParseException, /cache event/) do
      Crig::Providers::Gemini::Caching::CacheEvent.from_json(%({"Forgotten":{"name":"x","at":1}}))
    end
  end

  it "refuses an event that does not carry what its kind states" do
    # A field the derived deserializer requires is not defaulted.
    expect_raises(JSON::ParseException) do
      Crig::Providers::Gemini::Caching::CacheEvent.from_json(%({"Created":{"name":"x","at":1}}))
    end
    expect_raises(JSON::ParseException) do
      Crig::Providers::Gemini::Caching::CacheEvent.from_json(%({"Created":{"name":"x"},"Retired":{}}))
    end
  end
end
