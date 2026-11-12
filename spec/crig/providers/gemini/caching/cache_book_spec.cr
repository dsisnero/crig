require "../../../../spec_helper"

# Gemini's cache book (upstream `providers/gemini/caching.rs`'s `CacheBook`):
# what one request reads, creates, retires and extends, decided from the request
# bytes over shared state. Every cell drives it with an injected clock, so the
# ski-rental arithmetic is exact rather than wall-clock dependent.
private def cache_book_at(now : UInt64, policy : Crig::Providers::Gemini::Caching::AutoCache = cache_default_policy)
  Crig::Providers::Gemini::Caching::CacheBook.new(policy).with_clock(-> { now })
end

# A policy with small thresholds and implicit caching out of the way, so the
# book's decisions are readable at hand-written sizes.
private def cache_default_policy : Crig::Providers::Gemini::Caching::AutoCache
  Crig::Providers::Gemini::Caching::AutoCache.new(
    implicit_floor: 1_000_000_u64,
    implicit_ceiling: 1_000_000_u64,
    min_tokens: 10_u64,
    min_gain: 5_u64,
  )
end

private def cache_input(body : String)
  parsed = Crig::Providers::Gemini::Caching::RequestBody.parse(body.to_slice)
  raise "the body parses" unless parsed
  {parsed, Crig::Providers::Gemini::Caching::RequestBody.digests("m", parsed)}
end

private def cache_request_body(
  contents : Array(String),
  system : String = %({"parts":[{"text":"be brief"}]}),
) : String
  %({"contents":[#{contents.join(",")}],"systemInstruction":#{system}})
end

private def cache_user(text : String) : String
  %({"role":"user","parts":[{"text":"#{text}"}]})
end

private def cache_model(text : String) : String
  %({"role":"model","parts":[{"text":"#{text}"}]})
end

private def cache_lease(name : String, digest : String, covers : Int32, tokens : UInt64, expires_at : UInt64) : Crig::Providers::Gemini::Caching::Lease
  Crig::Providers::Gemini::Caching::Lease.new(
    name: name,
    digest: digest,
    covers: covers,
    tokens: tokens,
    expires_at: expires_at,
    model: "m",
  )
end

describe Crig::Providers::Gemini::Caching::AutoCache do
  it "pins the policy's defaults" do
    policy = Crig::Providers::Gemini::Caching::AutoCache.default

    policy.ttl_secs.should eq(3_600_u64)
    policy.implicit_floor.should eq(4_096_u64)
    policy.implicit_ceiling.should eq(16_000_u64)
    policy.min_tokens.should eq(1_024_u64)
    policy.min_gain.should eq(256_u64)
    policy.cached_ratio.should eq(0.1)
    # $0.50 per 1M tokens per hour of storage against $0.75 input.
    policy.storage_ratio_per_hour.should be_close(0.5 / 0.75, 1e-12)
  end
end

describe Crig::Providers::Gemini::Caching::CacheBook do
  it "plans nothing for a first request on a fresh book" do
    book = cache_book_at(1_000_u64)
    parsed, digests = cache_input(cache_request_body(contents: [cache_user("hello")]))

    plan = book.plan("m", digests, parsed, true)

    plan.read.should be_nil
    plan.create.should be_nil
    plan.retire.should be_empty
    plan.extend.should be_nil
    # The line is the request's first content boundary when nothing is cached.
    plan.line.should eq(digests[1])
    plan.coverable.should be > 0_u64
    book.leases.should be_empty
  end

  it "creates a prefix cache once a second conversation shares the prefix" do
    book = cache_book_at(1_000_u64)
    big_system = %({"parts":[{"text":"#{"x" * 4_100}"}]})

    # One conversation on the prefix is not enough: a cache read once never pays.
    first_parsed, first_digests = cache_input(cache_request_body(system: big_system, contents: [cache_user("one")]))
    book.plan("m", first_digests, first_parsed, true).create.should be_nil

    # A second conversation on the same prefix makes it worth caching.
    second_parsed, second_digests = cache_input(cache_request_body(system: big_system, contents: [cache_user("two")]))
    plan = book.plan("m", second_digests, second_parsed, true)

    create = plan.create.not_nil!
    create.covers.should eq(0)
    create.digest.should eq(second_digests[0])
    create.replaces.should be_nil
    create.estimate.should be >= 1_024_u64
  end

  it "records a created cache as a lease, an event and a billed write" do
    book = cache_book_at(1_000_u64)
    parsed, digests = cache_input(cache_request_body(contents: [cache_user("hi")]))
    plan = book.plan("m", digests, parsed, true)
    create = Crig::Providers::Gemini::Caching::Create.new(
      covers: 0,
      digest: digests[0],
      ttl_secs: 3_600_u64,
      estimate: 1_000_u64,
      expected: 1_000_u64,
    )

    lease = book.created(plan.line, create, "cachedContents/one", 900_u64, "m")

    lease.name.should eq("cachedContents/one")
    lease.covers.should eq(0)
    lease.expires_at.should eq(1_000_u64 + 3_600_u64)
    book.leases.map(&.name).should eq(["cachedContents/one"])

    event = book.events.last
    event.kind.created?.should be_true
    event.name.should eq("cachedContents/one")
    event.tokens.should eq(900_u64)
    # The event reports the calibrated expectation the plan used, not the raw
    # estimate.
    event.estimated.should eq(1_000_u64)

    report = book.report
    report.created.map(&.tokens).should eq([900_u64])
    cost = report.to_cache_cost
    cost.cache_writes.should eq(900_i64)
  end

  it "reads the longest cache it holds for the request" do
    book = cache_book_at(1_000_u64)
    body = cache_request_body(contents: [cache_user("hello"), cache_model("hi"), cache_user("again")])
    parsed, digests = cache_input(body)
    # A cache covering the first two contents.
    lease = cache_lease("cachedContents/two", digests[2], 2, 500_u64, 9_999_u64)
    book.restore([lease])

    plan = book.plan("m", digests, parsed, true)

    plan.read.not_nil!.name.should eq("cachedContents/two")
    plan.line.should eq(digests[2])
    # Coverable is what the cache holds plus the tail it does not, calibrated
    # at 1.0 before any creation was measured.
    plan.coverable.should be >= 500_u64
  end

  it "never reads a cache it knows has expired, and extends one near expiry" do
    body = cache_request_body(contents: [cache_user("hello"), cache_model("hi")])
    parsed, digests = cache_input(body)

    expired = cache_book_at(5_000_u64)
    expired.restore([cache_lease("cachedContents/old", digests[1], 1, 500_u64, 5_000_u64)])
    expired.plan("m", digests, parsed, true).read.should be_nil

    # Two calls one hour apart make the line's longest gap 3,600s, so a cache
    # with less than 1.5× that left is extended rather than read.
    near = cache_book_at(1_000_u64)
    near.plan("m", digests, parsed, true)
    near.with_clock(-> { 4_600_u64 })
    near.restore([cache_lease("cachedContents/near", digests[1], 1, 500_u64, 9_000_u64)])
    plan = near.plan("m", digests, parsed, true)
    plan.extend.not_nil!.lease.name.should eq("cachedContents/near")
    plan.extend.not_nil!.ttl_secs.should be >= 3_600_u64
  end

  it "retires a conversation cache nobody reads any more" do
    body = cache_request_body(contents: [cache_user("hello"), cache_model("hi"), cache_user("later")])
    parsed, digests = cache_input(body)

    book = cache_book_at(1_000_u64)
    lease = cache_lease("cachedContents/idle", digests[2], 2, 4_000_u64, 99_999_u64)
    book.restore([lease])
    book.plan("m", digests, parsed, true).retire.should be_empty

    # An hour without a read is a conversation that moved on.
    book.with_clock(-> { 5_000_u64 })
    plan = book.plan("m", digests, parsed, true)
    plan.retire.map(&.name).should eq(["cachedContents/idle"])
    # And an idle cache is not the one it reads.
    plan.read.should be_nil

    book.retired(lease)
    book.leases.should be_empty
    book.report.retired.should eq(["cachedContents/idle"])
    book.events.last.kind.retired?.should be_true
  end

  it "forgets a cache that answered 403" do
    book = cache_book_at(1_000_u64)
    lease = cache_lease("cachedContents/gone", "d-gone", 1, 500_u64, 9_999_u64)
    book.restore([lease])

    book.lost(lease)

    book.leases.should be_empty
    book.report.lost.should eq(["cachedContents/gone"])
    book.events.last.kind.lost?.should be_true
  end

  it "accumulates the premium a cache could have saved and then rolls" do
    policy = cache_default_policy
    body = cache_request_body(contents: [cache_user("one"), cache_model("two"), cache_user("three")])
    parsed, digests = cache_input(body)

    # Rolling over a *prefix* cache: the new conversation cache holds everything
    # but the newest content, and the prefix cache is not recorded as replaced —
    # it stays live until it goes idle.
    prefix_book = cache_book_at(1_000_u64, policy)
    prefix_book.restore([cache_lease("cachedContents/prefix", digests[0], 0, 200_u64, 99_999_u64)])
    line = prefix_book.plan("m", digests, parsed, true).line
    10.times { prefix_book.observe(line, "cachedContents/prefix", 4_000_u64, 200_u64) }

    created = prefix_book.plan("m", digests, parsed, true).create.not_nil!
    created.covers.should eq(2)
    created.digest.should eq(digests[2])
    created.replaces.should be_nil

    # Rolling a conversation cache the request has grown past: the new one
    # replaces it, which is what makes the old cache removable.
    grown_book = cache_book_at(1_000_u64, policy)
    previous = cache_lease("cachedContents/line", digests[1], 1, 120_u64, 99_999_u64)
    grown_book.restore([previous])
    line = grown_book.plan("m", digests, parsed, true).line
    10.times { grown_book.observe(line, "cachedContents/line", 4_000_u64, 120_u64) }

    rolled = grown_book.plan("m", digests, parsed, true).create.not_nil!
    rolled.covers.should eq(2)
    rolled.replaces.not_nil!.name.should eq("cachedContents/line")
  end

  it "stays inline above the implicit ceiling while implicit caching serves" do
    policy = Crig::Providers::Gemini::Caching::AutoCache.new(
      implicit_floor: 10_u64,
      implicit_ceiling: 100_u64,
      min_tokens: 10_u64,
      min_gain: 5_u64,
    )
    book = cache_book_at(1_000_u64, policy)
    # Two contents: only a request that has something after the cached prefix
    # consults the boundary a cache at `digests[1]` sits on.
    body = cache_request_body(contents: [cache_user("z" * 500), cache_model("reply")])
    parsed, digests = cache_input(body)
    lease = cache_lease("cachedContents/held", digests[1], 1, 500_u64, 99_999_u64)
    book.restore([lease])
    line = digests[1]

    # Above the ceiling with implicit caching unmeasured, the book goes inline:
    # it does not even read the cache it holds.
    book.plan("m", digests, parsed, true).read.should be_nil

    # Seen half-missing, implicit caching is no longer serving, so the explicit
    # cache is worth reading again.
    book.observe(line, nil, 4_000_u64, 0_u64)
    book.observe(line, nil, 4_000_u64, 0_u64)
    book.plan("m", digests, parsed, true).read.not_nil!.name.should eq("cachedContents/held")

    # Serving again (cached == coverable), it goes back inline.
    4.times { book.observe(line, nil, 4_000_u64, 4_000_u64) }
    book.plan("m", digests, parsed, true).read.should be_nil
  end

  it "does not retry a refused creation until the line grows past it" do
    policy = cache_default_policy
    book = cache_book_at(1_000_u64, policy)
    big_system = %({"parts":[{"text":"#{"y" * 4_100}"}]})

    # Two conversations sharing the prefix make it cacheable: the second one is
    # the request that decides to cache it.
    first_parsed, first_digests = cache_input(cache_request_body(system: big_system, contents: [cache_user("one")]))
    book.plan("m", first_digests, first_parsed, true).create.should be_nil
    parsed, digests = cache_input(cache_request_body(system: big_system, contents: [cache_user("two")]))
    plan = book.plan("m", digests, parsed, true)
    refused_at = plan.coverable
    plan.create.should_not be_nil

    book.create_failed(plan.line, refused_at, 400, "too small")
    book.events.last.kind.create_failed?.should be_true
    book.events.last.status.should eq(400)

    # The same request is not retried...
    book.plan("m", digests, parsed, true).create.should be_nil

    # ...until the line grows past the refusal by `min_gain`. A longer
    # conversation with the same prefix and first content lands on that line.
    grown = cache_request_body(
      system: big_system,
      contents: [cache_user("two"), cache_model("reply"), cache_user("more")],
    )
    grown_parsed, grown_digests = cache_input(grown)
    grown_plan = book.plan("m", grown_digests, grown_parsed, true)
    grown_plan.coverable.should be > refused_at + 5_u64
    grown_plan.create.should_not be_nil
  end

  it "restores checkpointed leases and prices their storage" do
    book = cache_book_at(1_000_u64)
    lease = cache_lease("cachedContents/kept", "d-kept", 1, 3_600_u64, 9_999_u64)

    book.restore([lease])
    book.leases.map(&.name).should eq(["cachedContents/kept"])

    # One hour of 3,600 tokens of storage.
    book.with_clock(-> { 4_600_u64 })
    book.report.token_hours.should be_close(3_600.0, 1e-9)
    book.report.live.map(&.name).should eq(["cachedContents/kept"])
  end
end
