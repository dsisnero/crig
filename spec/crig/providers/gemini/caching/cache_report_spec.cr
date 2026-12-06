require "../../../../spec_helper"

# What the book's caches did and cost (upstream `caching::CacheReport` and
# `CreatedCache`, #2628). Upstream derives serde on both, so a host can store a
# run's report and price it later: a report writes every field the derive names,
# `reads` as a name-keyed object (a `BTreeMap` there, so sorted), and each live
# cache as a `Lease`.
private def cache_report_lease(name : String = "cachedContents/one") : Crig::Providers::Gemini::Caching::Lease
  Crig::Providers::Gemini::Caching::Lease.new(
    name: name,
    digest: "a" * 64,
    covers: 1,
    tokens: 900_u64,
    expires_at: 9_999_u64,
    model: "gemini-2.5-flash",
  )
end

private def cache_report_filled : Crig::Providers::Gemini::Caching::CacheReport
  Crig::Providers::Gemini::Caching::CacheReport.new(
    created: [
      Crig::Providers::Gemini::Caching::CreatedCache.new("cachedContents/one", 900_u64, 1_700_u64),
    ],
    reads: {
      "cachedContents/two" => 2_u64,
      "cachedContents/one" => 3_u64,
    },
    retired: ["cachedContents/old"],
    lost: ["cachedContents/gone"],
    token_hours: 1.5,
    live: [cache_report_lease],
  )
end

describe Crig::Providers::Gemini::Caching::CreatedCache do
  it "writes and reads one created cache" do
    created = Crig::Providers::Gemini::Caching::CreatedCache.new(
      "cachedContents/one",
      900_u64,
      1_700_u64,
    )

    created.to_json.should eq(%({"name":"cachedContents/one","tokens":900,"at":1700}))

    restored = Crig::Providers::Gemini::Caching::CreatedCache.from_json(created.to_json)
    restored.name.should eq("cachedContents/one")
    restored.tokens.should eq(900_u64)
    restored.at.should eq(1_700_u64)
  end
end

describe Crig::Providers::Gemini::Caching::CacheReport do
  it "writes every field the derive names, with the reads sorted by name" do
    cache_report_filled.to_json.should eq(
      %({"created":[{"name":"cachedContents/one","tokens":900,"at":1700}],) +
      %("reads":{"cachedContents/one":3,"cachedContents/two":2},) +
      %("retired":["cachedContents/old"],) +
      %("lost":["cachedContents/gone"],) +
      %("token_hours":1.5,) +
      %("live":[{"name":"cachedContents/one","digest":"#{"a" * 64}",) +
      %("covers":1,"tokens":900,"expires_at":9999,"model":"gemini-2.5-flash"}]}),
    )
  end

  it "reads back the report it wrote" do
    restored = Crig::Providers::Gemini::Caching::CacheReport.from_json(cache_report_filled.to_json)

    restored.to_json.should eq(cache_report_filled.to_json)
    restored.reads.should eq({
      "cachedContents/two" => 2_u64,
      "cachedContents/one" => 3_u64,
    })
    restored.token_hours.should eq(1.5)
    restored.live.first.name.should eq("cachedContents/one")
    restored.live.first.expires_at.should eq(9_999_u64)
  end

  it "requires every field the derive names" do
    # `Default` is how a book starts, not how a stored report deserializes.
    expect_raises(JSON::ParseException) do
      Crig::Providers::Gemini::Caching::CacheReport.from_json(
        %({"created":[],"reads":{},"retired":[],"lost":[],"live":[]}),
      )
    end
    expect_raises(JSON::ParseException) do
      Crig::Providers::Gemini::Caching::CacheReport.from_json("{}")
    end
  end

  it "prices the run it reports" do
    cost = cache_report_filled.to_cache_cost

    # Creation is billed like input; storage is the token-hours it states.
    cost.cache_writes.should eq(900_i64)
    cost.storage_token_hours.should eq(1.5)
  end
end
