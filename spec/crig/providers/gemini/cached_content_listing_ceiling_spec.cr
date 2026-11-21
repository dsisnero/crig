require "../../../spec_helper"

# The `cachedContents` listing loop's termination guards (upstream #2379): a
# cursor that keeps changing stops at the page ceiling, and a repeated cursor
# stops rather than re-sending itself. Ported from the driver's
# `follow_cursors` cells in `driver/tests.rs`.
module Crig::Providers::Gemini
  describe "cached content listing guards (upstream #2379)" do
    it "stops a listing whose cursor keeps changing at the page ceiling" do
      ceiling = Crig::Providers::Internal::ModelListing::MAX_LISTING_PAGES
      responses = (0...(ceiling + 5)).map do |page|
        ScriptedCacheResponse.new(
          200,
          %({"cachedContents":[{"name":"cachedContents/c#{page}"}],"nextPageToken":"t#{page + 1}"})
        )
      end

      with_cached_contents_model(responses.to_a) do |caches, server|
        listed = caches.list_cached_contents

        listed.size.should eq(ceiling)
        server.requests.size.should eq(ceiling)
      end
    end

    it "stops on a repeated cursor rather than re-sending it" do
      with_cached_contents_model([
        ScriptedCacheResponse.new(200, %({"cachedContents":[{"name":"cachedContents/a"}],"nextPageToken":"same"})),
        ScriptedCacheResponse.new(200, %({"cachedContents":[{"name":"cachedContents/b"}],"nextPageToken":"same"})),
      ]) do |caches, server|
        caches.list_cached_contents.map(&.name).should eq(["cachedContents/a", "cachedContents/b"])
        server.requests.size.should eq(2)
      end
    end
  end
end
