require "../../../spec_helper"

# Ported from `providers/perplexity/extension/tests.rs` (upstream v0.44 #2750):
# Perplexity's extras read from a recorded reply. Both upstream cells reach their
# extras through a response's `ReplyExtras` door — one also asserts a foreign
# marker reads `None`, the other is in the nine streamed-extras parity cells — so
# both rows stay `missing` in **Phase 5**; what the port can pin today is the read
# itself, against the same recording.

private alias PerplexityOptions = Crig::Providers::Perplexity::PerplexityOptions
private alias PerplexityExtras = Crig::Providers::Perplexity::PerplexityExtras
private alias PerplexityExtension = Crig::Providers::Perplexity::Extension

describe "Perplexity's provider extension" do
  it "names its provider, its options and its extras" do
    PerplexityExtension::PROVIDER.should eq("perplexity")
    Crig::Providers::Registry::ProviderId.catalog(PerplexityExtension::PROVIDER).should_not be_nil
    PerplexityExtension::Options.new.provider.should eq(PerplexityExtension::PROVIDER)
    # It has no typed request option, so nothing is written and the request
    # carries no entry for it.
    PerplexityExtension::Options.new.sections.should be_empty
    Crig::Completion::Options::ProviderOptions.new.set(PerplexityExtension::Options.new).empty?.should be_true
  end

  # The recording the pinned corpus carries: fifteen citations and fifteen
  # search results, five follow-ups, and what the request cost.
  it "reads a recorded reply's extras" do
    raw = JSON.parse(extension_recorded_reply("perplexity/agent/completion_with_perplexity_options"))
    extras = PerplexityExtras.from_reply("openai.chat", raw)

    citations = extras.citations.not_nil!
    citations.size.should eq(15)
    citations.first.should eq("https://this-week-in-rust.org/blog/2026/07/22/this-week-in-rust-661/")

    results = extras.search_results.not_nil!
    results.size.should eq(15)
    first = results.first
    first.title.should eq("This Week in Rust 661")
    first.date.should eq("2026-07-22")
    first.last_updated.should eq("2026-08-10")
    first.source.should eq("web")
    first.snippet.should_not be_nil

    questions = extras.related_questions.not_nil!
    questions.size.should eq(5)
    questions.first.should eq(
      "What recent Rust tooling development was highlighted in This Week in Rust?",
    )

    cost = extras.cost.not_nil!
    cost.total_cost.should eq(0.00508)
    cost.request_cost.should eq(0.005)
    cost.input_tokens_cost.should eq(0.00002)
    cost.output_tokens_cost.should eq(0.00005)
    extras.search_context_size.should eq("low")
    # The reply carries no images, which reads nil rather than an empty list.
    extras.images.should be_nil

    # A sparse reply reads nil throughout, and a field of the wrong shape is an
    # error.
    sparse = PerplexityExtras.from_reply("openai.chat", JSON.parse("{}"))
    sparse.citations.should be_nil
    sparse.cost.should be_nil
    expect_raises(JSON::ParseException) do
      PerplexityExtras.from_reply("openai.chat", JSON.parse(%({"citations": "one"})))
    end
  end
end

private def perplexity_wire
  Crig::Providers::OpenAI::OpenAIConfig.with_key(
    Crig::Providers::OpenAI::Wire::Dialects::PERPLEXITY, "key",
  ).chat(Crig::Providers::Perplexity::SONAR)
end

# A stream's `raw` is the unary document (Phase 5's one `raw` shape), so the
# extras of the recorded stream equal those of the recorded unary answer of the
# same turn, its citations included.
describe "Perplexity's extras on both transports" do
  it "reads the same extras from a recorded stream and its unary answer" do
    streamed = extension_streamed_reply(
      perplexity_wire,
      extension_recorded_stream("perplexity/raw_stream_capture_matrix/stream_raw_exposes_terminal_usage_and_object"),
    ).extras(PerplexityExtension::PROVIDER, PerplexityExtras).not_nil!
    unary = extension_reply(
      perplexity_wire,
      extension_recorded_reply("perplexity/raw_capture_matrix/normalized_fields_match_raw_renormalized"),
    ).extras(PerplexityExtension::PROVIDER, PerplexityExtras).not_nil!

    streamed.should eq(unary)
    streamed.citations.try(&.size).should eq(18)
  end
end
