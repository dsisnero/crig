require "../../../../support/gemini_interactions_native"

private alias IO = GeminiInteractionsNative

describe "pinned Interactions options originals" do
  it "maps reasoning seed stop tier and temperature using the Interactions spelling" do
    options = IO::O::GenerationOptions.new.reasoning(IO::O::Effort::High).seed(3).stop(["END"]).service_tier(IO::O::ServiceTier::Priority)
    request = IO.request(options: options, temperature: 0.1)
    body = IO.sent(request)
    body["generation_config"].should eq(JSON.parse(%({"temperature":0.1,"thinking_level":"high","seed":3,"stop_sequences":["END"]})))
    body["service_tier"].as_s.should eq("priority")
    [IO::O::GenerationOptions.new.reasoning(IO::O::Reasoning.off), IO::O::GenerationOptions.new.top_p(0.5), IO::O::GenerationOptions.new.cache(IO::O::CacheRetention::Long)].each do |options|
      expect_raises(Crig::EncodeError) { IO.sent(IO.request(options: options)) }
    end
  end

  it "refuses every resume option and raw or provider fields rather than losing them" do
    resume = IO::G::GeminiConfig.new("k").interaction("interaction-1")
    options = IO::O::GenerationOptions.new.seed(1)
    expect_raises(Crig::EncodeError, /seed/) { resume.encode(IO.request(options: options), Crig::Wire::Mode::Unary) }
    encoded = resume.encode(IO.request(options: options.on_unsupported(IO::O::OnUnsupported::Ignore)), Crig::Wire::Mode::Unary)
    encoded.body.bytes.not_nil!.should be_empty
    [JSON.parse(%({"stream":true})), JSON.parse(%({"tools":[{"googleSearch":{}}]}))].each do |params|
      expect_raises(Crig::EncodeError, /additional_params/) { resume.encode(IO.request(params: params), Crig::Wire::Mode::Unary) }
    end
    request = IO.request
    request = request.with_provider_tool(Crig::Completion::Request::ProviderToolDefinition.new("googleSearch"))
    expect_raises(Crig::EncodeError, /additional_params.tools/) { resume.encode(request, Crig::Wire::Mode::Unary) }
  end

  it "uses catalog model reasoning facts and enforces endpoint bounds" do
    ["gemini-2.5-flash", "gemini-2.0-flash"].each do |model|
      expect_raises(Crig::EncodeError) { IO.sent(IO.request(options: IO::O::GenerationOptions.new.reasoning(IO::O::Effort::High)), model) }
    end
    [IO::O::GenerationOptions.new.reasoning(IO::O::Effort::Max), IO::O::GenerationOptions.new.reasoning(IO::O::Reasoning.budget(1024)), IO::O::GenerationOptions.new.seed(Int32::MAX.to_u64 + 1), IO::O::GenerationOptions.new.stop(%w[1 2 3 4 5 6]), IO::O::GenerationOptions.new.parallel_tool_calls(false), IO::O::GenerationOptions.new.verbosity(IO::O::Verbosity::Low)].each do |options|
      expect_raises(Crig::EncodeError) { IO.sent(IO.request(options: options)) }
    end
    body = IO.sent(IO.request(options: IO::O::GenerationOptions.new.seed(Int32::MAX.to_u64).stop(%w[1 2 3 4 5]).cache(IO::O::CacheRetention::Short).parallel_tool_calls(true)))
    body["generation_config"]["seed"].as_i.should eq(Int32::MAX)
    body["generation_config"]["stop_sequences"].as_a.size.should eq(5)
  end

  it "reads agent and previous-interaction parameters through the provider merge" do
    section = IO::G::Extension::InteractionsOptions.new.agent("research").agent_config(IO::G::Interactions::AgentConfig.dynamic).previous_interaction_id("int_0")
    request = IO.request.provider_option(IO::G::Extension::GeminiOptions.new.interactions(section))
    body = IO.sent(request)
    body.as_h.has_key?("model").should be_false
    body["agent"].as_s.should eq("research")
    body["agent_config"].should eq(JSON.parse(%({"type":"dynamic"})))
    body["previous_interaction_id"].as_s.should eq("int_0")
    IO.wire.replay_target.continues_stored?(request).should be_true
    request = IO.request(params: JSON.parse(%({"agent":null,"previous_interaction_id":null}))).provider_option(IO::G::Extension::GeminiOptions.new.interactions(section))
    IO.sent(request)["model"].as_s.should eq(IO::MODEL)
    IO.wire.replay_target.continues_stored?(request).should be_false
    resume = IO::G::GeminiConfig.new("k").interaction("int_0")
    request = IO.request.provider_option(IO::G::Extension::GeminiOptions.new.interactions(section))
    expect_raises(Crig::EncodeError, /provider options/) { resume.encode(request, Crig::Wire::Mode::Unary) }
  end
end
