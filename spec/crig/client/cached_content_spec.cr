require "../../spec_helper"

# The explicit context-cache verbs of a Gemini `cachedContents` model (upstream
# `client/cached_content.rs`, #2375): each is one call through the driver, and a
# request that targets an existing handle maps HTTP 403 and 404 to a cache that
# is gone. Creation is not a handle request, so its 403 stays the provider's.
private class CachedContentSpecTransport
  include Crig::Wire::Transport

  record Sent, method : String, resource : String

  getter sends = [] of Sent
  @steps = [] of Array(String) | Crig::ProviderError

  # Script one reply per send, in order: its frames, or the failure it raises.
  def script(*steps : Array(String) | Crig::ProviderError) : Nil
    items = [] of Array(String) | Crig::ProviderError
    steps.each { |step| items << step }
    @steps = items
  end

  def send(
    payload : Crig::Wire::Encoded,
    exchange : Crig::Wire::Exchange,
  ) : Crig::Wire::Opening(Crig::HttpClient::WireFrame)
    @sends << Sent.new(payload.request.method, payload.request.resource)
    step = @steps.shift? || raise "no scripted reply for send #{@sends.size}"
    Crig::Wire::Opening(Crig::HttpClient::WireFrame).new(-> { open(step) })
  end

  private def open(step : Array(String) | Crig::ProviderError) : Crig::Wire::Opened(Crig::HttpClient::WireFrame)
    case step
    in Crig::ProviderError
      raise step
    in Array(String)
      Crig::Wire::Opened(Crig::HttpClient::WireFrame).new(
        step.map { |text| Crig::HttpClient::WireFrame.text(text) }
      )
    end
  end
end

private def cached_content_model(
  transport : CachedContentSpecTransport,
  page_size : Int32 = Crig::Providers::Gemini::MAX_CACHE_PAGE_SIZE,
) : Crig::Driver::Model(Crig::Providers::Gemini::Wire::CachedContents, CachedContentSpecTransport)
  Crig::Driver::Model.new(
    Crig::Providers::Gemini::Wire::CachedContents.new(
      Crig::Providers::Gemini::GeminiConfig.new("test-key", "http://127.0.0.1:1"),
      page_size,
    ),
    transport,
  )
end

private def cached_content_json(name : String = "cachedContents/one") : String
  %({"name":"#{name}","model":"models/gemini-2.5-flash"})
end

private def cached_content_expired(status : Int32) : Crig::ProviderError
  Crig::ProviderError.from_http_response(status, %({"error":{"message":"gone"}}))
end

describe "Gemini cached-content model verbs" do
  it "creates a cache and answers with the resource" do
    transport = CachedContentSpecTransport.new
    transport.script([cached_content_json])

    content = cached_content_model(transport).create_cached_content(
      Crig::Providers::Gemini::NewCachedContent.new("gemini-2.5-flash").content("hello"),
    )

    content.name.should eq("cachedContents/one")
    transport.sends.first.method.should eq("POST")
    transport.sends.first.resource.should eq("/v1beta/cachedContents?key=test-key")
  end

  it "keeps a refused creation a provider response, not an expired cache" do
    # Only a request naming an existing handle can say the cache is gone; a
    # refused creation says the request was wrong.
    transport = CachedContentSpecTransport.new
    transport.script(cached_content_expired(403))

    error = expect_raises(Crig::ProviderError) do
      cached_content_model(transport).create_cached_content(
        Crig::Providers::Gemini::NewCachedContent.new("gemini-2.5-flash").content("hello"),
      )
    end

    error.cache_expired?.should be_false
    error.provider_response_status.should eq(403)
  end

  it "reads one cache and reports a handle that is gone" do
    transport = CachedContentSpecTransport.new
    transport.script([cached_content_json], cached_content_expired(404))

    model = cached_content_model(transport)
    model.get_cached_content("cachedContents/one").name.should eq("cachedContents/one")

    error = expect_raises(Crig::ProviderError) do
      model.get_cached_content("cachedContents/gone")
    end
    error.cache_expired?.should be_true
    # The reply and the handle it was about both ride on the verdict.
    error.provider_response_status.should eq(404)
    error.cache_name.should eq("cachedContents/gone")
  end

  it "follows the listing's cursors, one page per call" do
    first = %({"cachedContents":[#{cached_content_json("cachedContents/one")}],"nextPageToken":"page-2"})
    second = %({"cachedContents":[#{cached_content_json("cachedContents/two")}]})
    transport = CachedContentSpecTransport.new
    transport.script([first], [second])

    entries = cached_content_model(transport, page_size: 1).list_cached_contents

    entries.map(&.name).should eq(["cachedContents/one", "cachedContents/two"])
    transport.sends.size.should eq(2)
    transport.sends[0].resource.should eq("/v1beta/cachedContents?pageSize=1&key=test-key")
    transport.sends[1].resource.should eq(
      "/v1beta/cachedContents?pageSize=1&pageToken=page-2&key=test-key",
    )
  end

  it "stops at an empty cursor instead of re-sending the same page" do
    # An empty cursor counts as absent: re-sending it returns the same page
    # forever.
    page = %({"cachedContents":[#{cached_content_json}],"nextPageToken":""})
    transport = CachedContentSpecTransport.new
    transport.script([page])

    cached_content_model(transport).list_cached_contents.map(&.name).should eq(["cachedContents/one"])
    transport.sends.size.should eq(1)
  end

  it "pushes a cache's expiry back and deletes it" do
    transport = CachedContentSpecTransport.new
    transport.script([cached_content_json], [] of String, cached_content_expired(403))

    model = cached_content_model(transport)
    model.update_cached_content_expiry(
      "cachedContents/one",
      Crig::Providers::Gemini::CacheExpiry.ttl(600.seconds),
    ).name.should eq("cachedContents/one")
    transport.sends[0].method.should eq("PATCH")
    transport.sends[0].resource.should eq("/v1beta/cachedContents/one?updateMask=ttl&key=test-key")

    model.delete_cached_content("cachedContents/one")
    transport.sends[1].method.should eq("DELETE")

    # A cache deleted elsewhere counts as gone rather than as a failure the
    # caller has to interpret.
    error = expect_raises(Crig::ProviderError) do
      model.delete_cached_content("cachedContents/gone")
    end
    error.cache_expired?.should be_true
  end

  it "builds the model over the wire the client configures" do
    client = Crig::Providers::Gemini::Client.new("test-key", "http://127.0.0.1:1")
    model = client.cached_contents(page_size: 25)

    model.wire.page_size.should eq(25)
    model.name.should eq("gcp.gemini")
    # The legacy `cachedContents` client is retired: the wire model's verbs are
    # the only cache surface, as upstream's are.
    client.responds_to?(:cached_content_client).should be_false
  end
end
