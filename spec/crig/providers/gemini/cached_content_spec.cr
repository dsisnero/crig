require "../../../spec_helper"

module Crig::Providers::Gemini
  describe "cached content request types (upstream #2375)" do
    it "qualifies the model id idempotently" do
      Gemini.qualify_model("gemini-2.5-flash").should eq("models/gemini-2.5-flash")
      Gemini.qualify_model("models/gemini-2.5-flash").should eq("models/gemini-2.5-flash")
    end

    it "accepts a bare id or a full handle for the resource path" do
      Gemini.cached_content_resource_path("abc123").should eq("/v1beta/cachedContents/abc123")
      Gemini.cached_content_resource_path("cachedContents/abc123").should eq("/v1beta/cachedContents/abc123")
    end

    it "rejects a handle that would retarget the call" do
      ["abc?stale", "abc#frag", "abc/def", ""].each do |bad|
        expect_raises(Crig::EncodeError, /not a cached content handle/) do
          Gemini.cached_content_resource_path(bad)
        end
      end
    end

    it "serializes a ttl in Gemini's duration form" do
      CacheExpiry.ttl_string(600.seconds).should eq("600.000000000s")
    end

    it "replaces the expiry rather than sending both fields" do
      request = NewCachedContent.new("gemini-2.5-flash")
        .content("corpus")
        .expiry(CacheExpiry.ttl(60.seconds))
        .expiry(CacheExpiry.expire_time("2030-01-01T00:00:00Z"))

      request.ttl.should be_nil
      request.expire_time.should eq("2030-01-01T00:00:00Z")

      request = request.expiry(CacheExpiry.ttl(60.seconds))
      request.expire_time.should be_nil
      request.ttl.should eq("60.000000000s")
    end

    it "rejects an empty cache" do
      expect_raises(Crig::EncodeError, /needs contents or a system instruction/) do
        NewCachedContent.new("gemini-2.5-flash").display_name("empty").validate
      end
    end

    it "accumulates content blocks in the order they were added" do
      content = [
        JSON.parse(%({"parts":[{"text":"first","thought":false}],"role":"user"})),
        JSON.parse(%({"parts":[{"text":"second","thought":false}],"role":"user"})),
        JSON.parse(%({"parts":[{"text":"third","thought":false}],"role":"user"})),
      ]
      body = Crig::Providers::Gemini::NewCachedContent.new("gemini-2.5-flash")
        .content_block(content[0])
        .content_block(content[1])
        .content_block(content[2])
        .to_json_value

      # Each block is appended, never merged or reordered: the cache stores the
      # conversation in the order the caller built it.
      body["contents"].as_a.map { |block| block["parts"][0]["text"].as_s }
        .should eq(["first", "second", "third"])
    end

    it "omits unset fields from the create body" do
      body = NewCachedContent.new("gemini-2.5-flash")
        .content("corpus")
        .expiry(CacheExpiry.ttl(600.seconds))
        .to_json_value

      body.as_h.has_key?("expireTime").should be_false
      body.as_h.has_key?("tools").should be_false
      body.as_h.has_key?("systemInstruction").should be_false
      body["model"].as_s.should eq("models/gemini-2.5-flash")
      body["contents"].as_a.size.should eq(1)
      body["ttl"].as_s.should eq("600.000000000s")
    end

    it "deserializes a cached content resource" do
      content = CachedContent.from_json(%({
        "name":"cachedContents/abc","model":"models/gemini-2.5-flash",
        "displayName":"d","expireTime":"2030-01-01T00:00:00Z",
        "usageMetadata":{"totalTokenCount":42}
      }))

      content.name.should eq("cachedContents/abc")
      content.model.should eq("models/gemini-2.5-flash")
      content.display_name.should eq("d")
      content.expire_time.should eq("2030-01-01T00:00:00Z")
      content.usage_metadata.try(&.total_token_count).should eq(42)
    end
  end
end
