require "../../../spec_helper"

# Ported from `providers/xai/extension/tests.rs` (upstream v0.44 #2750): xAI's one
# option as the body each of its routes encodes, its reserved-leaf walk, and its
# extras read from the recordings and from a reply built here.
#
# Three upstream cells stay `missing` in **Phase 5**: two read their extras off a
# response's `ReplyExtras` door (one over the Responses recordings, one over a
# built Chat reply) and the third folds a hand-built stream. Their reads are
# pinned here against the same bytes.

private alias XaiOptions = Crig::Providers::XAI::XaiOptions
private alias XaiExtras = Crig::Providers::XAI::XaiExtras
private alias XaiExtension = Crig::Providers::XAI::Extension
private alias OpenAI = Crig::Providers::OpenAI

private XAI_MODEL = "grok-4.3"

private def xai_config
  OpenAI::OpenAIConfig.with_key(OpenAI::Wire::Dialects::XAI, "key")
end

private def xai_chat(model : String = XAI_MODEL)
  xai_config.chat(model)
end

private def xai_responses(model : String = XAI_MODEL)
  xai_config.responses(model)
end

describe "xAI's provider extension" do
  it "names its provider, its options and its extras" do
    XaiExtension::PROVIDER.should eq("xai")
    Crig::Providers::Registry::ProviderId.catalog(XaiExtension::PROVIDER).should_not be_nil
    XaiExtension::Options.new.provider.should eq(XaiExtension::PROVIDER)
  end

  # One option, in the shared section, so both routes read it.
  it "lands prompt_cache_key on chat" do
    body = extension_body(xai_chat, XaiOptions.new.prompt_cache_key("k"))
    body["prompt_cache_key"].not_nil!.as_s.should eq("k")
    xai_chat.describe.api.should eq("openai.chat")
  end

  it "lands prompt_cache_key on responses" do
    body = extension_body(xai_responses, XaiOptions.new.prompt_cache_key("k"))
    body["prompt_cache_key"].not_nil!.as_s.should eq("k")
    xai_responses.describe.api.should eq("openai.responses")
  end

  # Every option set at once writes no leaf a mapped option, the request or either
  # wire owns.
  it "writes no leaf the request or a mapped option owns" do
    options = XaiOptions.new.prompt_cache_key("k")
    extension_assert_no_reserved_leaf([xai_chat(XAI_MODEL), xai_chat("grok-3")], options)
    extension_assert_no_reserved_leaf([xai_responses(XAI_MODEL)], options)
  end

  # The two Responses recordings upstream reads: the smoke reply states 0 cost
  # ticks and no tools, and the web-search reply states two.
  it "reads the Responses recordings' extras" do
    smoke = XaiExtras.from_reply(
      "openai.responses",
      JSON.parse(extension_recorded_reply("xai/agent/completion_smoke")),
    )
    smoke.cost_in_usd_ticks.should eq(6_734_000)
    smoke.num_sources_used.should eq(0)
    smoke.num_server_side_tools_used.should eq(0)

    search = XaiExtras.from_reply(
      "openai.responses",
      JSON.parse(extension_recorded_reply("xai/web_search_citations/streamed_and_unary", 1)),
    )
    search.num_server_side_tools_used.should eq(2)
    search.cost_in_usd_ticks.should eq(188_046_000)
    search.server_side_tool_usage_details.not_nil!["web_search_calls"].as_i.should eq(2)
    search.num_sources_used.should eq(0)
  end

  # No recording sends usage on the Chat route, so the reply is built here.
  it "reads a built chat reply's extras" do
    raw = JSON.parse(%({"usage": {"cost_in_usd_ticks": 1200, "num_sources_used": 3}}))
    extras = XaiExtras.from_reply("openai.chat", raw)
    extras.cost_in_usd_ticks.should eq(1200)
    extras.num_sources_used.should eq(3)
    extras.num_server_side_tools_used.should be_nil
    extras.server_side_tool_usage_details.should be_nil

    # A field of the wrong shape is an error, as upstream's `Deserialize` makes it.
    expect_raises(JSON::ParseException) do
      XaiExtras.from_reply("openai.chat", JSON.parse(%({"usage": {"cost_in_usd_ticks": "lots"}})))
    end
  end
end
