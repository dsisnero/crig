require "../../../spec_helper"

# Ported from `providers/venice/extension/tests.rs` (upstream v0.44 #2750):
# Venice's `venice_parameters` block and its top-level key as the body the merge
# writes, the reserved-leaf walk, the field-setter law, and the extras read from
# the recording the upstream cell reads.
#
# `extras_from_a_unary_recording` reads its extras off a response's
# `ReplyExtras` door (**Phase 5**), and `extras_read_alike_from_a_recorded_stream`
# needs that door plus Phase 5's one `raw` shape (its row is registered there).
# The unary read is pinned here meanwhile.
private alias VeniceOptions = Crig::Providers::Venice::VeniceOptions
private alias VeniceShared = Crig::Providers::Venice::VeniceShared
private alias VeniceParameters = Crig::Providers::Venice::VeniceParameters
private alias VeniceExtras = Crig::Providers::Venice::VeniceExtras
private alias VeniceExtension = Crig::Providers::Venice::Extension
private alias Venice = Crig::Providers::Venice
private alias OpenAI = Crig::Providers::OpenAI

private def venice_chat_wire
  OpenAI::OpenAIConfig.with_key(OpenAI::Wire::Dialects::VENICE, "key").chat(Venice::QWEN3_5_9B)
end

# The `venice_parameters` object the merge writes for `parameters`.
private def venice_parameters_sent(parameters : VeniceParameters) : JSON::Any
  body = extension_body(venice_chat_wire, VeniceOptions.new.venice_parameters(parameters))
  body["venice_parameters"].not_nil!
end

describe "Venice's provider extension" do
  it "names its provider, its options and its extras" do
    VeniceExtension::PROVIDER.should eq("venice")
    Crig::Providers::Registry::ProviderId.catalog(VeniceExtension::PROVIDER).should_not be_nil
    VeniceExtension::Options.new.provider.should eq(VeniceExtension::PROVIDER)

    venice_chat_wire.describe.api.should eq("openai.chat")
    VeniceExtension::Extras.from_reply("openai.chat", JSON.parse("{}")).cost.should be_nil
  end

  it "lands character_slug under venice_parameters" do
    venice_parameters_sent(VeniceParameters.new.character_slug("alan-watts"))
      .to_json.should eq(%({"character_slug":"alan-watts"}))
  end

  it "lands strip_thinking_response under venice_parameters" do
    venice_parameters_sent(VeniceParameters.new.strip_thinking_response(true))
      .to_json.should eq(%({"strip_thinking_response":true}))
  end

  it "lands the web-search mode under venice_parameters" do
    venice_parameters_sent(VeniceParameters.new.enable_web_search(Venice::WebSearchMode::On))
      .to_json.should eq(%({"enable_web_search":"on"}))
  end

  it "lands enable_web_scraping under venice_parameters" do
    venice_parameters_sent(VeniceParameters.new.enable_web_scraping(true))
      .to_json.should eq(%({"enable_web_scraping":true}))
  end

  it "lands enable_x_search under venice_parameters" do
    venice_parameters_sent(VeniceParameters.new.enable_x_search(true))
      .to_json.should eq(%({"enable_x_search":true}))
  end

  it "lands enable_web_citations under venice_parameters" do
    venice_parameters_sent(VeniceParameters.new.enable_web_citations(true))
      .to_json.should eq(%({"enable_web_citations":true}))
  end

  it "lands include_search_results_in_stream under venice_parameters" do
    venice_parameters_sent(VeniceParameters.new.include_search_results_in_stream(true))
      .to_json.should eq(%({"include_search_results_in_stream":true}))
  end

  it "lands return_search_results_as_documents under venice_parameters" do
    venice_parameters_sent(VeniceParameters.new.return_search_results_as_documents(true))
      .to_json.should eq(%({"return_search_results_as_documents":true}))
  end

  it "lands include_venice_system_prompt under venice_parameters" do
    venice_parameters_sent(VeniceParameters.new.include_venice_system_prompt(false))
      .to_json.should eq(%({"include_venice_system_prompt":false}))
  end

  it "lands prompt_cache_key at the top level" do
    extension_body(venice_chat_wire, VeniceOptions.new.prompt_cache_key("k1"))["prompt_cache_key"]
      .not_nil!.as_s.should eq("k1")
  end

  # Every option set at once writes no leaf a mapped option or the request owns.
  it "writes no leaf the request or a mapped option owns" do
    options = VeniceOptions.new
      .prompt_cache_key("k")
      .venice_parameters(
        VeniceParameters.new
          .character_slug("c")
          .strip_thinking_response(true)
          .enable_web_search(Venice::WebSearchMode::Auto)
          .enable_web_scraping(true)
          .enable_x_search(true)
          .enable_web_citations(true)
          .include_search_results_in_stream(true)
          .return_search_results_as_documents(true)
          .include_venice_system_prompt(true),
      )
    extension_assert_no_reserved_leaf([venice_chat_wire], options)
  end

  # Each parameter setter equals the `venice_parameters` form, as a value and as
  # the sections it writes.
  it "makes each parameter setter equal the nested form" do
    nested = ->(parameters : VeniceParameters) { VeniceOptions.new.venice_parameters(parameters) }
    pairs = [
      {VeniceOptions.new.character_slug("alan"), nested.call(VeniceParameters.new.character_slug("alan"))},
      {VeniceOptions.new.strip_thinking_response(true),
       nested.call(VeniceParameters.new.strip_thinking_response(true))},
      {VeniceOptions.new.enable_web_search(Venice::WebSearchMode::Auto),
       nested.call(VeniceParameters.new.enable_web_search(Venice::WebSearchMode::Auto))},
      {VeniceOptions.new.enable_web_citations(true),
       nested.call(VeniceParameters.new.enable_web_citations(true))},
      {VeniceOptions.new.include_venice_system_prompt(false),
       nested.call(VeniceParameters.new.include_venice_system_prompt(false))},
      {VeniceOptions.new.prompt_cache_key("k").enable_web_search(Venice::WebSearchMode::On).enable_web_citations(true),
       VeniceOptions.new.prompt_cache_key("k").venice_parameters(
         VeniceParameters.new.enable_web_search(Venice::WebSearchMode::On).enable_web_citations(true),
       )},
    ]
    pairs.each do |(short, long)|
      short.sections.should eq(long.sections)
      short.sections["*"].not_nil!.as_h.not_nil!["venice_parameters"]
        .as_h.not_nil!.should_not be_empty
    end
    # A forward starts from an empty block and keeps what an earlier call set.
    VeniceOptions.new.character_slug("c").enable_web_citations(true).sections["*"]
      .not_nil!.to_json.should eq(%({"venice_parameters":{"character_slug":"c","enable_web_citations":true}}))
    VeniceOptions.new.sections["*"].not_nil!.as_h.not_nil!.should be_empty
  end

  # The upstream `extras_from_a_unary_recording` reads through a response's door;
  # its portable half is pinned here against the same recording
  # (`venice/agent/completion_smoke`).
  it "reads a recorded reply's extras" do
    raw = JSON.parse(extension_recorded_reply("venice/agent/completion_smoke"))
    extras = VeniceExtras.from_reply("openai.chat", raw)
    cost = extras.cost.not_nil!
    cost.usd.should eq(0.0002562)
    cost.diem.should eq(0.0)
    echo = extras.venice_parameters.not_nil!
    echo.enable_e2ee.should eq(true)
    # The port groups the echoed parameters under `parameters`; upstream's echo is
    # flat. The values are the same.
    echo.parameters.include_venice_system_prompt.should eq(true)
    echo.parameters.enable_web_search.should eq(Venice::WebSearchMode::Off)
    echo.parameters.disable_thinking.should eq(false)
    echo.web_search_citations.should be_empty
  end
end

# A stream's `raw` is the unary document (Phase 5's one `raw` shape): what the
# turn cost reads the same both ways, and Venice's echoed parameters are its
# unary body's alone.
describe "Venice's extras on both transports" do
  it "reads the same cost from a recorded stream and its unary answer" do
    streamed = extension_streamed_reply(
      venice_chat_wire,
      extension_recorded_stream("venice/turn_termination_matrix/streaming_truncated_turn_reports_length_and_cap"),
    ).extras(VeniceExtension::PROVIDER, VeniceExtras).not_nil!
    unary = extension_reply(
      venice_chat_wire,
      extension_recorded_reply("venice/turn_termination_matrix/blocking_truncated_turn_reports_length_and_cap"),
    ).extras(VeniceExtension::PROVIDER, VeniceExtras).not_nil!

    streamed.cost.should_not be_nil
    streamed.cost.should eq(unary.cost)
    unary.venice_parameters.should_not be_nil
    streamed.venice_parameters.should be_nil
  end
end
