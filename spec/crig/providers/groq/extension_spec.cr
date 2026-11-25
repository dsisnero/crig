require "../../../spec_helper"

# Ported from `providers/groq/extension/tests.rs` (upstream v0.44 #2750): Groq's
# options as the body the merge writes into one of Groq's routes, and its extras
# read from a recorded reply. The base builder is empty because these cells are
# about the provider layer: what it contributes to the body, and what it must not
# touch.
private alias GroqOptions = Crig::Providers::Groq::GroqOptions
private alias GroqExtras = Crig::Providers::Groq::GroqExtras
private alias GroqFormat = Crig::Providers::Groq::ReasoningFormat
private alias GroqSearch = Crig::Providers::Groq::SearchSettings
private alias GroqCitation = Crig::Providers::Groq::CitationOptions
private alias GroqExtension = Crig::Providers::Groq::Extension

private def groq_wire
  Crig::Providers::OpenAI::OpenAIConfig.with_key(
    Crig::Providers::OpenAI::Wire::Dialects::GROQ, "key",
  ).completion("qwen/qwen3-32b")
end

private def groq_body(options : GroqOptions) : Crig::Completion::Options::FinalBody
  request = Crig::Completion::Request::CompletionRequest.new(
    [Crig::Completion::Message.user("hi")],
  ).provider_option(options)
  Crig::Completion::Options::FinalBody.request_params(groq_wire, request) do |_input|
    {} of String => JSON::Any
  end
end

describe "Groq's provider extension" do
  it "writes every option at the top level, from the shared section" do
    groq_body(GroqOptions.new.reasoning_format(GroqFormat::Hidden))["reasoning_format"]
      .not_nil!.as_s.should eq("hidden")
    groq_body(GroqOptions.new.include_reasoning(false))["include_reasoning"]
      .not_nil!.as_bool.should be_false
    groq_body(GroqOptions.new.citation_options(GroqCitation::Disabled))["citation_options"]
      .not_nil!.as_s.should eq("disabled")

    settings = GroqSearch.new
      .exclude_domains(["example.com"])
      .include_domains(["rust-lang.org"])
      .country("canada")
    body = groq_body(GroqOptions.new.search_settings(settings))["search_settings"].not_nil!.as_h.not_nil!
    body["exclude_domains"].as_a.map(&.as_s).should eq(["example.com"])
    body["include_domains"].as_a.map(&.as_s).should eq(["rust-lang.org"])
    body["country"].as_s.should eq("canada")
  end

  # Groq refuses both at once, so setting one clears the other.
  it "keeps reasoning_format and include_reasoning exclusive" do
    one = groq_body(GroqOptions.new.reasoning_format(GroqFormat::Parsed).include_reasoning(true))
    one["include_reasoning"].not_nil!.as_bool.should be_true
    one["reasoning_format"].should be_nil

    the_other = groq_body(GroqOptions.new.include_reasoning(true).reasoning_format(GroqFormat::Raw))
    the_other["reasoning_format"].not_nil!.as_s.should eq("raw")
    the_other["include_reasoning"].should be_nil
  end

  it "writes no leaf the request or a mapped option owns" do
    reserved = %w[model messages stream temperature max_tokens top_p seed stop reasoning cache
      service_tier verbosity parallel_tool_calls tools tool_choice response_format]

    options = GroqOptions.new
      .include_reasoning(true)
      .search_settings(GroqSearch.new.country("us"))
      .citation_options(GroqCitation::Enabled)

    sections = options.sections[Crig::Completion::Options::ProviderOptions::SHARED].as_h.not_nil!
    sections.keys.should eq(%w[include_reasoning search_settings citation_options])
    sections.each_key { |key| reserved.should_not contain(key) }
  end

  it "reads its extras from a recorded reply, and refuses a wrong shape" do
    raw = JSON.parse(%({
      "x_groq": {"id": "req_1"},
      "usage": {"queue_time": 0.1, "prompt_time": 0.2, "completion_time": 0.3, "total_time": 0.6},
      "service_tier": "on_demand",
      "system_fingerprint": "fp_1",
      "choices": [{"message": {"executed_tools": [{"name": "web_search"}]}}]
    }))

    extras = GroqExtras.from_reply("openai.chat", raw)
    extras.x_groq.not_nil!.as_h.not_nil!["id"].as_s.should eq("req_1")
    extras.queue_time.should eq(0.1)
    extras.prompt_time.should eq(0.2)
    extras.completion_time.should eq(0.3)
    extras.total_time.should eq(0.6)
    extras.service_tier.should eq("on_demand")
    extras.system_fingerprint.should eq("fp_1")
    extras.executed_tools.not_nil!.first.as_h.not_nil!["name"].as_s.should eq("web_search")

    # A field the reply lacks is nil, not an error — and so is an empty list.
    sparse = GroqExtras.from_reply(
      "openai.chat",
      JSON.parse(%({"choices": [{"message": {"executed_tools": []}}]})),
    )
    sparse.queue_time.should be_nil
    sparse.x_groq.should be_nil
    sparse.executed_tools.should be_nil

    # A field of the wrong shape is an error, as upstream's `Deserialize` makes it.
    expect_raises(JSON::ParseException) do
      GroqExtras.from_reply("openai.chat", JSON.parse(%({"usage": {"queue_time": "soon"}})))
    end
  end

  # The marker's three names are what makes the extension findable: the key the
  # request stores under, the options that answer for it, and the view a reply is
  # read through.
  it "names its provider, its options and its extras alike" do
    GroqExtension::PROVIDER.should eq("groq")
    # The key is also the vendor the model catalog files Groq under.
    Crig::Providers::Registry::ProviderId.catalog(GroqExtension::PROVIDER).should_not be_nil
    GroqExtension::Options.new.provider.should eq(GroqExtension::PROVIDER)

    empty = GroqExtension::Extras.from_reply("openai.chat", JSON.parse("{}"))
    empty.queue_time.should be_nil
    empty.system_fingerprint.should be_nil
  end
end

# A stream's `raw` is the unary document (Phase 5's one `raw` shape), so the
# extras of the recorded stream equal those of the recorded unary answer of the
# same prompt, its `x_groq` envelope and timings included.
describe "Groq's extras on both transports" do
  it "reads the same extras from a recorded stream and its unary answer" do
    streamed_reply = extension_streamed_reply(
      groq_wire,
      extension_recorded_stream("groq/agent_tool_sessions/parallel_tool_calls_single_turn_streaming"),
    )
    unary_reply = extension_reply(
      groq_wire,
      extension_recorded_reply("groq/agent_tool_sessions/parallel_tool_calls_single_turn_nonstreaming"),
    )
    streamed = streamed_reply.extras(GroqExtension::PROVIDER, GroqExtras)
    unary = unary_reply.extras(GroqExtension::PROVIDER, GroqExtras)

    [streamed, unary].each do |extras|
      extras.not_nil!.x_groq.should_not be_nil
      extras.not_nil!.queue_time.should_not be_nil
      extras.not_nil!.total_time.should_not be_nil
    end
    streamed.not_nil!.service_tier.should eq(unary.not_nil!.service_tier)
    streamed.not_nil!.system_fingerprint.should eq(unary.not_nil!.system_fingerprint)
    # Another provider's marker reads nothing off the same reply.
    unary_reply.extras(
      Crig::Providers::DeepSeek::Extension::PROVIDER,
      Crig::Providers::DeepSeek::DeepSeekExtras,
    ).should be_nil
  end
end
