require "../../../../spec_helper"

# The cache book's I/O against the `cachedContents` resource (upstream
# `client/gemini_caching.rs`): `prove` keeps the checkpointed leases Google still
# has, `close` deletes the ones it does not need. Both take a `cachedContents`
# model, as upstream does, so a stub transport stands in for Google.
private class CacheBookIoTransport
  include Crig::Wire::Transport

  record Send, method : String, path : String

  getter sends = [] of Send
  # The resource body Google would answer with, per request path.
  property bodies = {} of String => String
  # The failure a read or a delete raises, per request path.
  property failures = {} of String => Crig::ProviderError
  property delete_failures = {} of String => Crig::ProviderError

  def send(
    payload : Crig::Wire::Encoded,
    exchange : Crig::Wire::Exchange,
  ) : Crig::Wire::Opening(Crig::HttpClient::WireFrame)
    path = URI.parse(payload.request.resource).path
    delete = payload.request.method == "DELETE"
    @sends << Send.new(payload.request.method, path)

    failure = delete ? @delete_failures[path]? : @failures[path]?
    return Crig::Wire::Opening(Crig::HttpClient::WireFrame).failed(failure) if failure

    body = @bodies[path]? || "{}"
    Crig::Wire::Opening.ready(
      Crig::Wire::Opened(Crig::HttpClient::WireFrame).new([Crig::HttpClient::WireFrame.text(body)]),
    )
  end
end

private def cache_io_model(
  transport : CacheBookIoTransport,
) : Crig::Driver::Model(Crig::Providers::Gemini::Wire::CachedContents, CacheBookIoTransport)
  Crig::Driver::Model.new(
    Crig::Providers::Gemini::Wire::CachedContents.new(
      Crig::Providers::Gemini::GeminiConfig.new("test-key", "http://127.0.0.1:1"),
    ),
    transport,
  )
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

private def cache_io_path(name : String) : String
  "/v1beta/#{name}"
end

private def cache_io_resource(name : String, display_name : String?) : String
  %({"name":"#{name}","model":"models/m","displayName":#{display_name.nil? ? "null" : display_name.to_json}})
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

    transport = CacheBookIoTransport.new
    # The display name ends with the first 40 characters of the digest, which is
    # how a resumed run recognizes its own cache.
    transport.bodies[cache_io_path(kept.name)] = cache_io_resource(
      kept.name,
      "rig-cache-#{Crig::Providers::Gemini::Caching::RequestBody.short_digest(kept.digest)}",
    )
    # A cache under the right name but a different digest is somebody else's.
    transport.bodies[cache_io_path(stale.name)] = cache_io_resource(stale.name, "rig-cache-unknown")

    book.prove(cache_io_model(transport)).should eq(1)

    transport.sends.map(&.method).should eq(["GET", "GET"])
    transport.sends.map(&.path).should eq([
      cache_io_path("cachedContents/kept"),
      cache_io_path("cachedContents/stale"),
    ])
    book.leases.map(&.name).should eq(["cachedContents/kept"])
    # A cache that no longer matches is forgotten, and said to be lost.
    book.report.lost.should eq(["cachedContents/stale"])
    book.events.map(&.kind.to_s).should eq(["Lost"])
  end

  it "forgets a lease whose lookup fails, whatever the failure" do
    book = cache_io_book
    gone = cache_io_lease("cachedContents/gone", "c" * 64)
    book.restore([gone])

    transport = CacheBookIoTransport.new
    transport.failures[cache_io_path(gone.name)] = cache_io_expired(gone.name)

    book.prove(cache_io_model(transport)).should eq(0)
    book.leases.should be_empty
    book.report.lost.should eq(["cachedContents/gone"])
  end

  it "deletes every cache it holds and retires it, counting a gone cache as deleted" do
    book = cache_io_book
    first = cache_io_lease("cachedContents/first", "d" * 64)
    second = cache_io_lease("cachedContents/second", "e" * 64)
    book.restore([first, second])

    transport = CacheBookIoTransport.new
    # The second cache is already gone: a 403 counts as deleted, as upstream
    # states it.
    transport.delete_failures[cache_io_path(second.name)] = cache_io_expired(second.name)

    book.close(cache_io_model(transport))

    transport.sends.map(&.method).should eq(["DELETE", "DELETE"])
    transport.sends.map(&.path).should eq([
      cache_io_path("cachedContents/first"),
      cache_io_path("cachedContents/second"),
    ])
    book.leases.should be_empty
    book.report.retired.should eq(["cachedContents/first", "cachedContents/second"])
    book.events.map(&.kind.to_s).should eq(["Retired", "Retired"])
  end
end
