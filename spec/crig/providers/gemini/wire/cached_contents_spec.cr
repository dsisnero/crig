require "../../../../spec_helper"

# Gemini's `cachedContents` wire (upstream `providers/gemini/cached_content.rs`,
# #2375): one explicit context-cache verb per request — create, get, list,
# update expiry, delete — over a whole JSON reply that is the resource, one
# listing page, or an empty acknowledgement. A handle is validated before
# anything is built, so a `?`, `#` or `/` in an id cannot retarget the call.
private def gemini_cached_contents_wire(
  page_size : Int32 = Crig::Providers::Gemini::MAX_CACHE_PAGE_SIZE,
) : Crig::Providers::Gemini::Wire::CachedContents
  Crig::Providers::Gemini::Wire::CachedContents.new(
    Crig::Providers::Gemini::GeminiConfig.new("test-key", "http://127.0.0.1:1"),
    page_size,
  )
end

private def gemini_cached_content_new : Crig::Providers::Gemini::NewCachedContent
  Crig::Providers::Gemini::NewCachedContent.new("gemini-2.5-flash")
    .content("A reusable document corpus")
    .expiry(Crig::Providers::Gemini::CacheExpiry.ttl(600.seconds))
end

private def gemini_cached_contents_encode(
  request : Crig::Providers::Gemini::CachedContentRequest,
  wire : Crig::Providers::Gemini::Wire::CachedContents = gemini_cached_contents_wire,
) : Crig::Wire::Encoded
  wire.encode(request, Crig::Wire::Mode::Unary)
end

private def gemini_cached_contents_body(encoded : Crig::Wire::Encoded) : JSON::Any
  JSON.parse(String.new(encoded.body.bytes || Bytes.empty))
end

private def gemini_cached_contents_call(replies : Array(String))
  Crig::Driver::Model.new(
    gemini_cached_contents_wire,
    WireSpecLocalTransport.new(replies.map { |reply| Crig::HttpClient::WireFrame.text(reply) }),
  )
end

private def gemini_cached_content_json(name : String = "cachedContents/one") : String
  %({"name":"#{name}","model":"models/gemini-2.5-flash","usageMetadata":{"totalTokenCount":4100}})
end

describe Crig::Providers::Gemini::Wire::CachedContents do
  it "creates a cache with the body the caller described" do
    encoded = gemini_cached_contents_encode(
      Crig::Providers::Gemini::CachedContentRequest.create(gemini_cached_content_new),
    )

    encoded.request.method.should eq("POST")
    encoded.request.resource.should eq("/v1beta/cachedContents?key=test-key")
    encoded.framing.should eq(Crig::HttpClient::Framing::Whole)

    body = gemini_cached_contents_body(encoded)
    body["model"].as_s.should eq("models/gemini-2.5-flash")
    body["contents"].as_a.size.should eq(1)
    body["contents"].as_a.first["role"].as_s.should eq("user")
    # Gemini's duration encoding keeps the fractional seconds.
    body["ttl"].as_s.should eq("600.000000000s")
    # Only what the caller set is sent.
    body["displayName"]?.should be_nil
    body["expireTime"]?.should be_nil
  end

  it "refuses an empty cache before anything is built" do
    empty = Crig::Providers::Gemini::NewCachedContent.new("gemini-2.5-flash")

    expect_raises(
      Crig::EncodeError,
      /needs contents or a system instruction/,
    ) do
      gemini_cached_contents_encode(Crig::Providers::Gemini::CachedContentRequest.create(empty))
    end
  end

  it "reads, patches and deletes the handle the caller named" do
    get = gemini_cached_contents_encode(
      Crig::Providers::Gemini::CachedContentRequest.get("cachedContents/one"),
    )
    get.request.method.should eq("GET")
    get.request.resource.should eq("/v1beta/cachedContents/one?key=test-key")
    (get.body.bytes || Bytes.empty).should be_empty

    patched = gemini_cached_contents_encode(
      Crig::Providers::Gemini::CachedContentRequest.update_expiry(
        "cachedContents/one",
        Crig::Providers::Gemini::CacheExpiry.ttl(600.seconds),
      ),
    )
    patched.request.method.should eq("PATCH")
    patched.request.resource.should eq("/v1beta/cachedContents/one?updateMask=ttl&key=test-key")
    gemini_cached_contents_body(patched)["ttl"].as_s.should eq("600.000000000s")

    at = gemini_cached_contents_encode(
      Crig::Providers::Gemini::CachedContentRequest.update_expiry(
        "cachedContents/one",
        Crig::Providers::Gemini::CacheExpiry.expire_time("2026-01-01T00:00:00Z"),
      ),
    )
    at.request.resource.should eq("/v1beta/cachedContents/one?updateMask=expireTime&key=test-key")
    gemini_cached_contents_body(at)["expireTime"].as_s.should eq("2026-01-01T00:00:00Z")

    deleted = gemini_cached_contents_encode(
      Crig::Providers::Gemini::CachedContentRequest.delete("cachedContents/one"),
    )
    deleted.request.method.should eq("DELETE")
    deleted.request.resource.should eq("/v1beta/cachedContents/one?key=test-key")
  end

  it "refuses a handle that could retarget the request path" do
    # The id is spliced into the path, so a `?`, `#` or `/` would send the call
    # somewhere else — and delete is one of these verbs.
    ["cachedContents/a/b", "cachedContents/one?alt=json", "", "cachedContents/"].each do |handle|
      expect_raises(Crig::EncodeError, /not a cached content handle/) do
        gemini_cached_contents_encode(Crig::Providers::Gemini::CachedContentRequest.delete(handle))
      end
    end
  end

  it "asks for one page at a time and encodes the cursor" do
    first = gemini_cached_contents_encode(Crig::Providers::Gemini::CachedContentRequest.list)
    first.request.resource.should eq("/v1beta/cachedContents?pageSize=1000&key=test-key")

    sized = gemini_cached_contents_encode(
      Crig::Providers::Gemini::CachedContentRequest.list,
      gemini_cached_contents_wire(page_size: 25),
    )
    sized.request.resource.should eq("/v1beta/cachedContents?pageSize=25&key=test-key")

    # A cursor is caller data: percent-encoding keeps it from injecting a query.
    next_page = gemini_cached_contents_encode(
      Crig::Providers::Gemini::CachedContentRequest.list("page/2+next?x"),
    )
    next_page.request.resource.should eq(
      "/v1beta/cachedContents?pageSize=1000&pageToken=page%2F2%2Bnext%3Fx&key=test-key",
    )
  end

  it "reports the provider, with no model to address" do
    descriptor = gemini_cached_contents_wire.describe

    descriptor.name.should eq("gcp.gemini")
    descriptor.model.should be_nil
  end

  it "classifies a resource, a page, and an acknowledgement apart" do
    decoder = gemini_cached_contents_wire.decoder

    resource = decoder.classify(Crig::HttpClient::WireFrame.text(gemini_cached_content_json))
    resource.kind.known?.should be_true
    resource.known.not_nil!.kind.resource?.should be_true
    resource.known.not_nil!.resource.usage_metadata.not_nil!.total_token_count.should eq(4100_i64)

    page = decoder.classify(Crig::HttpClient::WireFrame.text(
      %({"cachedContents":[#{gemini_cached_content_json}],"nextPageToken":"next"}),
    ))
    page.kind.known?.should be_true
    page.known.not_nil!.kind.page?.should be_true
    page.known.not_nil!.entries.size.should eq(1)
    page.known.not_nil!.next_page_token.should eq("next")

    # An empty object is a deletion acknowledgement, not an empty cache.
    ack = decoder.classify(Crig::HttpClient::WireFrame.text("{}"))
    ack.kind.known?.should be_true
    ack.known.not_nil!.kind.acknowledged?.should be_true
  end

  it "treats a body it cannot read as corrupt, not as an absent cache" do
    decoder = gemini_cached_contents_wire.decoder

    # Malformed JSON.
    decoder.classify(Crig::HttpClient::WireFrame.text(%({"name":))).kind.corrupt?.should be_true
    # Valid JSON that is none of the three shapes: an acknowledgement carries no
    # fields, and a resource requires a name.
    decoder.classify(Crig::HttpClient::WireFrame.text(%({"foo":1}))).kind.corrupt?.should be_true
    decoder.classify(Crig::HttpClient::WireFrame.text(%({"name":5}))).kind.corrupt?.should be_true
  end

  it "ends a reply with no body as an acknowledgement" do
    answer = gemini_cached_contents_call([] of String)
      .call(Crig::Providers::Gemini::CachedContentRequest.delete("cachedContents/one"))

    answer.kind.acknowledged?.should be_true
    answer.entries.should be_empty
  end

  it "reads a page's entries through the fold" do
    page = Crig::Providers::Gemini::CachedContentPage.new(
      [Crig::Providers::Gemini::CachedContent.from_json(gemini_cached_content_json)],
      "next",
    )
    answer = gemini_cached_contents_call([page.to_json])
      .call(Crig::Providers::Gemini::CachedContentRequest.list)

    answer.entries.map(&.name).should eq(["cachedContents/one"])
    answer.next_page_token.should eq("next")
  end
end
