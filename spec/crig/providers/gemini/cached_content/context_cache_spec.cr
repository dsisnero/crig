require "../../../../spec_helper"

# The explicit context-cache operation (upstream
# `providers/gemini/cached_content.rs::ContextCache`, #2375): one `cachedContents` verb per call, whose reply is the one answer it
# carried — a resource, a listing page, or an acknowledgement — and whose fold
# finishes without ever failing.
private def context_cache_wire(
  page_size : Int32 = Crig::Providers::Gemini::MAX_CACHE_PAGE_SIZE,
) : Crig::Providers::Gemini::Wire::CachedContents
  Crig::Providers::Gemini::Wire::CachedContents.new(
    Crig::Providers::Gemini::GeminiConfig.new("test-key", "http://127.0.0.1:1"),
    page_size,
  )
end

private def context_cache_call : Crig::Wire::Call
  Crig::Wire::Call.new(Crig::Providers::Gemini::Wire::CachedContents.new(
    Crig::Providers::Gemini::GeminiConfig.new("test-key", "http://127.0.0.1:1"),
  ).describe, Crig::Wire::Mode::Unary)
end

private def context_cache_reply : Crig::Wire::Reply
  Crig::Wire::Reply.new("gcp.gemini")
end

describe Crig::Providers::Gemini::ContextCache do
  it "answers with the resource the reply carried" do
    answer = Crig::Driver::Model.new(
      context_cache_wire,
      WireSpecLocalTransport.new([
        Crig::HttpClient::WireFrame.text(
          %({"name":"cachedContents/one","model":"models/gemini-2.5-flash"}),
        ),
      ]),
    ).call(Crig::Providers::Gemini::CachedContentRequest.get("cachedContents/one"))

    answer.kind.resource?.should be_true
    answer.resource.name.should eq("cachedContents/one")
    answer.resource.model.should eq("models/gemini-2.5-flash")
  end

  it "folds any reply into the answer it carried, never failing" do
    op = Crig::Providers::Gemini::ContextCache.new
    fold = op.fold(
      Crig::Providers::Gemini::CachedContentRequest.delete("cachedContents/one"),
      context_cache_call,
    )
    fold.should be_a(Crig::Providers::Gemini::CachedContentFold)

    [
      Crig::Providers::Gemini::CachedContentReply.acknowledged,
      Crig::Providers::Gemini::CachedContentReply.page_value(
        Crig::Providers::Gemini::CachedContentPage.from_json(%({"cachedContents":[]})),
      ),
    ].each do |answer|
      fold.finish(answer, context_cache_reply).should be(answer)
    end
  end

  it "accepts every request, including a handle the wire will refuse" do
    # The wire validates the handle before it builds a request, so the
    # operation itself rejects nothing.
    op = Crig::Providers::Gemini::ContextCache.new
    op.validate(Crig::Providers::Gemini::CachedContentRequest.get("cachedContents/a/b"))
    op.validate(Crig::Providers::Gemini::CachedContentRequest.create(
      Crig::Providers::Gemini::NewCachedContent.new("gemini-2.5-flash"),
    ))
  end
end
