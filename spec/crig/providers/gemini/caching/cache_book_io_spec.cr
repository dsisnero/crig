require "../../../../spec_helper"

# The cache book's I/O against the `cachedContents` resource (upstream
# `client/gemini_caching.rs`): `prove` keeps the checkpointed leases Google still
# has, `close` deletes the ones it does not need. A stub client stands in for
# Google so the decisions are pinned without a server.
private class CacheStubClient < Crig::Providers::Gemini::CachedContentClient
  getter gets = [] of String
  getter deletes = [] of String

  def initialize
    super(Crig::Providers::Gemini::Client.new("test-key", "http://127.0.0.1:1"))
  end

  # The resource Google would return, or the failure it would raise.
  property resources = {} of String => Crig::Providers::Gemini::CachedContent
  property failures = {} of String => Crig::ProviderError
  property delete_failures = {} of String => Crig::ProviderError

  def get(name : String) : Crig::Providers::Gemini::CachedContent
    @gets << name
    raise @failures[name] if @failures.has_key?(name)

    @resources[name]? || raise Crig::ProviderError.response("no cache named #{name}")
  end

  def delete(name : String) : Nil
    @deletes << name
    raise @delete_failures[name] if @delete_failures.has_key?(name)
  end
end

private def cache_io_book(now : UInt64 = 1_000_u64) : Crig::Providers::Gemini::Caching::CacheBook
  Crig::Providers::Gemini::Caching::CacheBook.new.with_clock(-> { now })
end

private def cache_io_lease(name : String, digest : String) : Crig::Providers::Gemini::Caching::Lease
  Crig::Providers::Gemini::Caching::Lease.new(
    name: name,
    digest: digest,
    covers: 1,
    tokens: 500_u64,
    expires_at: 9_999_u64,
    model: "m",
  )
end

private def cache_io_resource(name : String, display_name : String?) : Crig::Providers::Gemini::CachedContent
  Crig::Providers::Gemini::CachedContent.from_json(
    %({"name":"#{name}","model":"models/m","displayName":#{display_name.nil? ? "null" : display_name.to_json}}),
  )
end

private def cache_io_expired(name : String) : Crig::ProviderError
  Crig::ProviderError.cache_expired(
    name,
    Crig::ProviderResponseError.new(status: 403, body: %({"error":{"message":"cache expired"}})),
  )
end

describe "Gemini cache book I/O" do
  it "keeps only the leases Google still has under their digest" do
    book = cache_io_book
    kept = cache_io_lease("cachedContents/kept", "a" * 64)
    stale = cache_io_lease("cachedContents/stale", "b" * 64)
    book.restore([kept, stale])

    caches = CacheStubClient.new
    # The display name ends with the first 40 characters of the digest, which is
    # how a resumed run recognizes its own cache.
    caches.resources[kept.name] = cache_io_resource(kept.name, "rig-cache-#{Crig::Providers::Gemini::Caching::RequestBody.short_digest(kept.digest)}")
    # A cache under the right name but a different digest is somebody else's.
    caches.resources[stale.name] = cache_io_resource(stale.name, "rig-cache-unknown")

    book.prove(caches).should eq(1)

    caches.gets.should eq(["cachedContents/kept", "cachedContents/stale"])
    book.leases.map(&.name).should eq(["cachedContents/kept"])
    # A cache that no longer matches is forgotten, and said to be lost.
    book.report.lost.should eq(["cachedContents/stale"])
    book.events.map(&.kind.to_s).should eq(["Lost"])
  end

  it "forgets a lease whose lookup fails, whatever the failure" do
    book = cache_io_book
    gone = cache_io_lease("cachedContents/gone", "c" * 64)
    book.restore([gone])

    caches = CacheStubClient.new
    caches.failures[gone.name] = cache_io_expired(gone.name)

    book.prove(caches).should eq(0)
    book.leases.should be_empty
    book.report.lost.should eq(["cachedContents/gone"])
  end

  it "deletes every cache it holds and retires it, counting a gone cache as deleted" do
    book = cache_io_book
    first = cache_io_lease("cachedContents/first", "d" * 64)
    second = cache_io_lease("cachedContents/second", "e" * 64)
    book.restore([first, second])

    caches = CacheStubClient.new
    # The second cache is already gone: a 403 counts as deleted, as upstream
    # states it.
    caches.delete_failures[second.name] = cache_io_expired(second.name)

    book.close(caches)

    caches.deletes.should eq(["cachedContents/first", "cachedContents/second"])
    book.leases.should be_empty
    book.report.retired.should eq(["cachedContents/first", "cachedContents/second"])
    book.events.map(&.kind.to_s).should eq(["Retired", "Retired"])
  end
end
