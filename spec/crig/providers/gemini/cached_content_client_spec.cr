require "../../../spec_helper"

module Crig::Providers::Gemini
  describe "cached content client lifecycle (upstream #2375)" do
    ok = ->(body : String) { ScriptedCacheResponse.new(200, body) }

    it "creates a cached content and decodes the resource" do
      handle = %({"name":"cachedContents/leaky","model":"models/gemini-2.5-flash"})
      with_cached_contents_model([ok.call(handle)]) do |caches, server|
        created = caches.create_cached_content(NewCachedContent.new("gemini-2.5-flash").content("corpus"))

        created.name.should eq("cachedContents/leaky")
        request = server.requests.first
        request.method.should eq("POST")
        request.resource.should eq("/v1beta/cachedContents?key=test-key")
        JSON.parse(request.body)["model"].as_s.should eq("models/gemini-2.5-flash")
      end
    end

    it "gets a cached content by bare id or full handle" do
      handle = %({"name":"cachedContents/leaky","model":"models/gemini-2.5-flash"})
      with_cached_contents_model([ok.call(handle), ok.call(handle)]) do |caches, server|
        caches.get_cached_content("leaky").name.should eq("cachedContents/leaky")
        caches.get_cached_content("cachedContents/leaky").name.should eq("cachedContents/leaky")

        server.requests.map(&.resource).should eq([
          "/v1beta/cachedContents/leaky?key=test-key",
          "/v1beta/cachedContents/leaky?key=test-key",
        ])
      end
    end

    it "refuses a mis-targeting handle before it reaches the socket" do
      with_cached_contents_model([] of ScriptedCacheResponse) do |caches, server|
        ["abc?stale", "abc#frag", "abc/def", ""].each do |smuggled|
          expect_raises(Crig::ProviderError, /not a cached content handle/) do
            caches.get_cached_content(smuggled)
          end
          expect_raises(Crig::ProviderError, /not a cached content handle/) do
            caches.delete_cached_content(smuggled)
          end
          expect_raises(Crig::ProviderError, /not a cached content handle/) do
            caches.update_cached_content_expiry(smuggled, CacheExpiry.ttl(60.seconds))
          end
        end

        server.requests.should be_empty
      end
    end

    it "puts the update mask after the validated path" do
      handle = %({"name":"cachedContents/n3v1qk0nqz9k","model":"models/gemini-2.5-flash"})
      with_cached_contents_model([ok.call(handle)]) do |caches, server|
        caches.update_cached_content_expiry("cachedContents/n3v1qk0nqz9k", CacheExpiry.ttl(600.seconds))

        request = server.requests.first
        request.method.should eq("PATCH")
        request.resource.should eq("/v1beta/cachedContents/n3v1qk0nqz9k?updateMask=ttl&key=test-key")
      end
    end

    it "sends each recorded path with the key in the query" do
      handle = %({"name":"cachedContents/leaky","model":"models/gemini-2.5-flash"})
      with_cached_contents_model([ok.call(handle), ok.call(handle), ok.call(handle), ok.call("{}")]) do |caches, server|
        caches.create_cached_content(NewCachedContent.new("gemini-2.5-flash").content("corpus"))
        caches.get_cached_content("leaky")
        caches.update_cached_content_expiry("leaky", CacheExpiry.ttl(600.seconds))
        caches.delete_cached_content("cachedContents/leaky")

        server.requests.map(&.resource).should eq([
          "/v1beta/cachedContents?key=test-key",
          "/v1beta/cachedContents/leaky?key=test-key",
          "/v1beta/cachedContents/leaky?updateMask=ttl&key=test-key",
          "/v1beta/cachedContents/leaky?key=test-key",
        ])
        server.requests.map(&.method).should eq(["POST", "GET", "PATCH", "DELETE"])
      end
    end

    it "follows the listing cursor" do
      page_one = %({"cachedContents":[{"name":"cachedContents/one"}],"nextPageToken":"two"})
      page_two = %({"cachedContents":[{"name":"cachedContents/two"}]})
      with_cached_contents_model([ok.call(page_one), ok.call(page_two)], page_size: 1) do |caches, server|
        caches.list_cached_contents.map(&.name).should eq(["cachedContents/one", "cachedContents/two"])

        server.requests.map(&.resource).should eq([
          "/v1beta/cachedContents?pageSize=1&key=test-key",
          "/v1beta/cachedContents?pageSize=1&pageToken=two&key=test-key",
        ])
      end
    end

    it "leaves a single page listing unchanged" do
      page = %({"cachedContents":[{"name":"cachedContents/a"},{"name":"cachedContents/b"}]})
      with_cached_contents_model([ok.call(page)]) do |caches, server|
        caches.list_cached_contents.map(&.name).should eq(["cachedContents/a", "cachedContents/b"])
        server.requests.size.should eq(1)
      end
    end

    it "stops paginating on an empty cursor" do
      page_one = %({"cachedContents":[{"name":"cachedContents/a"}],"nextPageToken":""})
      page_two = %({"cachedContents":[{"name":"cachedContents/b"}]})
      with_cached_contents_model([ok.call(page_one), ok.call(page_two)], page_size: 1) do |caches, server|
        caches.list_cached_contents.map(&.name).should eq(["cachedContents/a"])
        server.requests.size.should eq(1)
      end
    end

    it "percent-encodes the cursor" do
      page_one = %({"cachedContents":[{"name":"cachedContents/a"}],"nextPageToken":"weird token&x=1"})
      page_two = %({"cachedContents":[{"name":"cachedContents/b"}]})
      with_cached_contents_model([ok.call(page_one), ok.call(page_two)], page_size: 1) do |caches, server|
        caches.list_cached_contents.map(&.name).should eq(["cachedContents/a", "cachedContents/b"])

        server.requests[1].resource.should contain("pageToken=weird+token%26x%3D1")
      end
    end

    it "acknowledges an empty-bodied delete but answers no get" do
      with_cached_contents_model([ok.call(""), ok.call("")]) do |caches, _server|
        caches.delete_cached_content("cachedContents/leaky")
        expect_raises(Crig::ProviderError, /not one cached content/) do
          caches.get_cached_content("cachedContents/leaky")
        end
      end
    end

    it "treats a delete's empty object as the acknowledgement" do
      with_cached_contents_model([ok.call("{}")]) do |caches, _server|
        caches.delete_cached_content("leaky")
      end
    end

    it "reports a malformed resource body as a decode error" do
      with_cached_contents_model([ok.call(%({"name":5}))]) do |caches, _server|
        error = expect_raises(Crig::ProviderError) do
          caches.get_cached_content("leaky")
        end
        error.kind.json?.should be_true
      end
    end

    it "names the shape a reply of the other shape carried" do
      page = %({"cachedContents":[{"name":"cachedContents/a"}]})
      resource = %({"name":"cachedContents/leaky"})
      with_cached_contents_model([ok.call(page), ok.call(resource)]) do |caches, _server|
        expect_raises(Crig::ProviderError, /listing page/) do
          caches.get_cached_content("leaky")
        end
        expect_raises(Crig::ProviderError, /not a listing page/) do
          caches.list_cached_contents
        end
      end
    end

    it "reports a non-success reply for an existing handle as an expiry" do
      with_cached_contents_model([ScriptedCacheResponse.new(403, %({"error":{"message":"forbidden"}}))]) do |caches, _server|
        error = expect_raises(Crig::ProviderError) do
          caches.get_cached_content("leaky")
        end
        error.kind.provider_response?.should be_true
      end
    end
  end
end
