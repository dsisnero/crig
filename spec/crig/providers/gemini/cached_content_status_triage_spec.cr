require "../../../spec_helper"

# Non-success triage for the `cachedContents` resource client (upstream #2379):
# a request targeting an existing handle maps 403/404 to a distinct expiry
# error, while every other failure keeps its status as a provider response.
module Crig::Providers::Gemini
  describe "cached content status triage (upstream #2379)" do
    gone = %({"error":{"code":404,"message":"CachedContent not found (or permission denied)."}})

    it "reports an expired handle for a 404 without captured headers" do
      with_cached_contents_client([ScriptedCacheResponse.new(404, gone)]) do |caches, _server|
        error = expect_raises(Crig::Completion::CompletionError) do
          caches.get("cachedContents/abc123")
        end

        error.kind.cache_expired?.should be_true
        error.cache_name.should eq("cachedContents/abc123")
        error.provider_response_status.should eq(404)
        error.provider_response_body.to_s.should contain("permission denied")
      end
    end

    it "triages a non-success response rather than deserializing it" do
      with_cached_contents_client([ScriptedCacheResponse.new(404, gone)]) do |caches, _server|
        error = expect_raises(Crig::Completion::CompletionError) do
          caches.get("cachedContents/abc123")
        end

        error.kind.cache_expired?.should be_true
        error.kind.json_error?.should be_false
      end
    end

    it "reports a 403 on an existing handle as expired like a 404" do
      body = %({"error":{"code":403,"message":"You do not have permission to access the CachedContent."}})
      with_cached_contents_client([ScriptedCacheResponse.new(403, body)]) do |caches, _server|
        error = expect_raises(Crig::Completion::CompletionError) do
          caches.delete("cachedContents/abc123")
        end

        error.kind.cache_expired?.should be_true
        error.cache_name.should eq("cachedContents/abc123")
      end
    end

    it "reports a 403 on create as an API error, not an expiry" do
      body = %({"error":{"code":403,"message":"Generative Language API has not been used in project 1234 before or it is disabled."}})
      with_cached_contents_client([ScriptedCacheResponse.new(403, body)]) do |caches, _server|
        error = expect_raises(Crig::Completion::CompletionError) do
          caches.create(NewCachedContent.new("gemini-2.5-flash").content("corpus"))
        end

        error.kind.cache_expired?.should be_false
        error.kind.provider_response?.should be_true
        error.provider_response_status.should eq(403)
        error.provider_response_body.to_s.should contain("has not been used in project")
      end
    end

    it "reports a server error as its status rather than an expiry" do
      body = %({"error":{"code":500,"message":"Internal error encountered."}})
      with_cached_contents_client([ScriptedCacheResponse.new(500, body)]) do |caches, _server|
        error = expect_raises(Crig::Completion::CompletionError) do
          caches.get("cachedContents/abc123")
        end

        error.kind.cache_expired?.should be_false
        error.kind.provider_response?.should be_true
        error.provider_response_status.should eq(500)
        error.provider_response_body.to_s.should contain("Internal error")
      end
    end

    it "carries its status when the rejection has no body" do
      with_cached_contents_client([] of ScriptedCacheResponse) do |caches, _server|
        error = expect_raises(Crig::Completion::CompletionError) do
          caches.get("cachedContents/abc123")
        end

        error.kind.cache_expired?.should be_false
        error.kind.provider_response?.should be_true
        error.provider_response_status.should eq(501)
        error.provider_response_body.should eq("")
      end
    end

    it "names the expired handle in its message" do
      with_cached_contents_client([ScriptedCacheResponse.new(404, gone)]) do |caches, _server|
        error = expect_raises(Crig::Completion::CompletionError) do
          caches.get("cachedContents/abc123")
        end

        error.message.to_s.should contain("cached content `cachedContents/abc123` is expired or was deleted")
      end
    end
  end
end
