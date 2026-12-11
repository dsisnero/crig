require "../../../spec_helper"
require "log/spec"

# Ported from `providers/openai/extension/tests.rs`,
# `providers/openai/extension/responses/tests.rs` and `providers/openai/extension/chat.rs`
# (upstream v0.44 #2750): OpenAI's options as the bodies they encode to, its
# sections as they serialize, and its extras read from a recorded Chat reply and
# from built Responses bodies.
#
# One upstream cell does not land here and stays registered in `plans/v44.md`:
# the extras of a recorded **stream** (they need the one `raw` shape, which is
# Phase 5's). The model-fact body check landed with 8H, in
# `spec/crig/providers/openai/options_check_spec.cr`.
private alias StubExt = Crig::Providers::OpenAI::Extension
private alias StubOptions = Crig::Providers::OpenAI::OpenAiOptions
private alias StubShared = Crig::Providers::OpenAI::OpenAiShared
private alias StubChat = Crig::Providers::OpenAI::ChatOptions
private alias StubPrediction = Crig::Providers::OpenAI::Prediction
private alias StubModality = Crig::Providers::OpenAI::Modality
private alias StubAudioFormat = Crig::Providers::OpenAI::AudioFormat
private alias StubWebSearch = Crig::Providers::OpenAI::WebSearchOptions
private alias StubSearchSize = Crig::Providers::OpenAI::SearchContextSize
private alias StubLocation = Crig::Providers::OpenAI::ApproximateLocation
private alias StubResponses = Crig::Providers::OpenAI::OpenAiResponsesOptions
private alias StubReasoning = Crig::Providers::OpenAI::ReasoningOptions
private alias StubSummary = Crig::Providers::OpenAI::ReasoningSummaryLevel
private alias StubMode = Crig::Providers::OpenAI::ReasoningMode
private alias StubContext = Crig::Providers::OpenAI::ReasoningContext
private alias StubInclude = Crig::Providers::OpenAI::Include
private alias StubTruncation = Crig::Providers::OpenAI::TruncationStrategy
private alias StubManagement = Crig::Providers::OpenAI::ContextManagement
private alias StubCyber = Crig::Providers::OpenAI::CyberAccess
private alias StubPrograms = Crig::Providers::OpenAI::AccessPrograms
private alias StubExtras = Crig::Providers::OpenAI::OpenAiExtras
private alias StubProviderOptions = Crig::Completion::Options::ProviderOptions

private def openai_chat_wire(model : String)
  Crig::Providers::OpenAI::OpenAIConfig.with_key(
    Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "key",
  ).chat(model)
end

private def openai_responses_wire(model : String)
  Crig::Providers::OpenAI::OpenAIConfig.with_key(
    Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "key",
  ).responses(model)
end

private def chat_body(chat : StubChat) : Crig::Completion::Options::FinalBody
  extension_body(openai_chat_wire(Crig::Providers::OpenAI::GPT_4_1_MINI), StubOptions.new.chat(chat))
end

describe "OpenAI's Chat options" do
  it "writes logit_bias under logit_bias" do
    body = chat_body(StubChat.new.logit_bias(50256, -100).logit_bias(13, 5))
    body["logit_bias"].should eq(JSON.parse(%({"13": 5, "50256": -100})))
  end

  it "writes a prediction as the content prediction" do
    chat_body(StubChat.new.prediction("fn main() {}"))["prediction"]
      .should eq(JSON.parse(%({"type": "content", "content": "fn main() {}"})))
  end

  it "writes logprobs at the top level" do
    chat_body(StubChat.new.logprobs(true))["logprobs"].not_nil!.as_bool.should be_true
  end

  it "writes top_logprobs at the top level" do
    chat_body(StubChat.new.top_logprobs(5))["top_logprobs"].not_nil!.as_i.should eq(5)
  end

  it "writes frequency_penalty at the top level" do
    chat_body(StubChat.new.frequency_penalty(0.5))["frequency_penalty"].not_nil!.as_f.should eq(0.5)
  end

  it "writes presence_penalty at the top level" do
    chat_body(StubChat.new.presence_penalty(-0.5))["presence_penalty"].not_nil!.as_f.should eq(-0.5)
  end

  it "writes modalities at the top level" do
    body = chat_body(StubChat.new.modalities([StubModality::Text, StubModality::Audio]))
    body["modalities"].should eq(JSON.parse(%(["text", "audio"])))
  end

  it "writes the spoken output at the top level" do
    chat_body(StubChat.new.audio("alloy", StubAudioFormat::Pcm16))["audio"]
      .should eq(JSON.parse(%({"voice": "alloy", "format": "pcm16"})))
  end

  it "writes web_search_options at the top level" do
    options = StubWebSearch.new
      .search_context_size(StubSearchSize::Low)
      .user_location(
        StubLocation.new
          .city("Paris")
          .country("FR")
          .region("Ile-de-France")
          .timezone("Europe/Paris"),
      )
    chat_body(StubChat.new.web_search_options(options))["web_search_options"].should eq(JSON.parse(
      %({"search_context_size": "low", "user_location": {"type": "approximate",) +
      %("approximate": {"city": "Paris", "country": "FR", "region": "Ile-de-France",) +
      %("timezone": "Europe/Paris"}}}),
    ))
  end

  # OpenAI defaults to Responses: the Chat section is skipped there, with no
  # warning.
  it "does not send the Chat section on Responses" do
    wire = openai_responses_wire(Crig::Providers::OpenAI::GPT_4_1_MINI)
    options = StubOptions.new.chat(StubChat.new.logprobs(true))
    Log.capture(level: Log::Severity::Warn) do |logs|
      body = extension_body(wire, options)
      body["logprobs"].should be_nil
      logs.empty
    end
  end

  # Raw `additional_params` rank above typed options.
  it "lets raw additional_params beat typed options" do
    body = extension_body(
      openai_chat_wire(Crig::Providers::OpenAI::GPT_4_1_MINI),
      StubOptions.new.chat(StubChat.new.frequency_penalty(0.5)),
      JSON.parse(%({"frequency_penalty": 1.0})),
    )
    body["frequency_penalty"].not_nil!.as_f.should eq(1.0)
  end

  it "writes no leaf the request or a mapped option owns" do
    chat = StubChat.new
      .logit_bias(1, 1)
      .prediction("p")
      .logprobs(true)
      .top_logprobs(1)
      .frequency_penalty(0.1)
      .presence_penalty(0.1)
      .modalities([StubModality::Text])
      .audio("alloy", StubAudioFormat::Mp3)
      .web_search_options(StubWebSearch.new.search_context_size(StubSearchSize::High))
    extension_assert_no_reserved_leaf(
      [
        openai_chat_wire(Crig::Providers::OpenAI::GPT_4_1_MINI),
        openai_chat_wire(Crig::Providers::OpenAI::GPT_5_6),
        openai_chat_wire(Crig::Providers::OpenAI::GPT_6_SOL),
      ],
      StubOptions.new.chat(chat),
    )
  end

  it "reads its extras from a recorded reply" do
    raw = JSON.parse(
      extension_recorded_reply("openai/raw_capture_matrix/chat_raw_round_trips_typed"),
    )
    extras = StubExtras.from_reply("openai.chat", raw)

    extras.service_tier.should eq("default")
    extras.system_fingerprint.should eq("fp_0b80e335b8")
    completion = extras.completion_tokens_details.not_nil!
    completion.reasoning_tokens.should eq(0)
    completion.accepted_prediction_tokens.should eq(0)
    completion.rejected_prediction_tokens.should eq(0)
    prompt = extras.prompt_tokens_details.not_nil!
    prompt.cached_tokens.should eq(0)
    prompt.audio_tokens.should eq(0)
    # The recording states `"annotations": []`, which reads as absent rather than
    # as an empty list — a streamed document omits it.
    extras.annotations.should be_nil
  end

  # A fully set shared section serializes under `"*"`, and no section is sent for
  # a route the options leave empty.
  it "serializes the shared section under the shared key" do
    options = StubOptions.new.shared(
      StubShared.new
        .store(false)
        .metadata("tenant", "acme")
        .prompt_cache_key("k1")
        .safety_identifier("u-1"),
    )
    entry = StubProviderOptions.new.set(options)
    JSON::Any.new(entry.get("openai").not_nil!).should eq(JSON.parse(
      %({"*": {"store": false, "metadata": {"tenant": "acme"},) +
      %("prompt_cache_key": "k1", "safety_identifier": "u-1"}}),
    ))
  end

  # Options that set nothing leave no entry.
  it "leaves no entry for options that set nothing" do
    entry = StubProviderOptions.new.set(StubOptions.new)
    entry.contains?("openai").should be_false
  end

  # A compatible server's text `reasoning` gives no reasoning fields rather than
  # failing the whole view, and a reply with no envelope fields reads all nil.
  it "reads a text reasoning as no reasoning" do
    extras = StubExtras.from_reply(
      "openai.responses",
      JSON.parse(%({"reasoning": "thought about it", "service_tier": "flex", "output": []})),
    )
    extras.service_tier.should eq("flex")
    extras.reasoning_effort.should be_nil
    extras.reasoning_summary.should be_nil
    extras.reasoning_mode.should be_nil
    extras.reasoning_context.should be_nil
    extras.phases.should be_nil

    empty = StubExtras.from_reply("openai.responses", JSON.parse("{}"))
    empty.should eq(StubExtras.new)
  end

  # Each `OpenAiOptions` field setter equals its section form, as a value and as
  # the JSON it serializes to.
  it "makes the field setters equal the section form" do
    shared = ->(section : StubShared) { StubOptions.new.shared(section) }
    responses = ->(section : StubResponses) { StubOptions.new.responses(section) }
    pairs = [
      {StubOptions.new.store(false), shared.call(StubShared.new.store(false))},
      {StubOptions.new.metadata("k", "v"), shared.call(StubShared.new.metadata("k", "v"))},
      {StubOptions.new.prompt_cache_key("key"), shared.call(StubShared.new.prompt_cache_key("key"))},
      {StubOptions.new.safety_identifier("user"), shared.call(StubShared.new.safety_identifier("user"))},
      {
        StubOptions.new.reasoning_summary(StubSummary::Auto),
        responses.call(StubResponses.new.reasoning_summary(StubSummary::Auto)),
      },
      {
        StubOptions.new.include([StubInclude::ReasoningEncryptedContent]),
        responses.call(StubResponses.new.include([StubInclude::ReasoningEncryptedContent])),
      },
      {StubOptions.new.conversation("conv"), responses.call(StubResponses.new.conversation("conv"))},
      {StubOptions.new.truncation(StubTruncation::Auto), responses.call(StubResponses.new.truncation(StubTruncation::Auto))},
      {StubOptions.new.background(true), responses.call(StubResponses.new.background(true))},
      {StubOptions.new.max_tool_calls(3), responses.call(StubResponses.new.max_tool_calls(3))},
      {
        StubOptions.new
          .store(false)
          .metadata("k", "v")
          .reasoning_summary(StubSummary::Detailed)
          .background(true),
        StubOptions.new
          .shared(StubShared.new.store(false).metadata("k", "v"))
          .responses(
            StubResponses.new
              .reasoning_summary(StubSummary::Detailed)
              .background(true),
          ),
      },
    ]
    pairs.each do |(short, long)|
      short.should eq(long)
      JSON::Any.new(short.sections).should eq(JSON::Any.new(long.sections))
      JSON::Any.new(short.sections).should_not eq(JSON::Any.new(StubOptions.new.sections))
    end
  end
end

# Every Responses option set, for the two cells that read the whole section.
private def openai_fully_set_responses : StubResponses
  StubResponses.new
    .reasoning_summary(StubSummary::Detailed)
    .reasoning_mode(StubMode::Pro)
    .reasoning_context(StubContext::AllTurns)
    .include([StubInclude::FileSearchCallResults, StubInclude::MessageOutputTextLogprobs])
    .conversation("conv_1")
    .truncation(StubTruncation::Disabled)
    .context_management([StubManagement.compaction])
    .prompt_cache_comparison("resp_0")
    .background(true)
    .max_tool_calls(4)
    .top_logprobs(5)
    .access_programs(StubPrograms.cyber(StubCyber::DaybreakBlue))
end

# The sections a fully set Responses options type writes.
private def openai_responses_sections : JSON::Any
  entry = StubProviderOptions.new.set(StubOptions.new.responses(openai_fully_set_responses))
  JSON::Any.new(entry.get("openai").not_nil!)
end

describe "OpenAI's Responses options" do
  it "serializes a fully set section under its route" do
    openai_responses_sections.should eq(JSON.parse(
      %({"openai.responses": {) +
      %("reasoning": {"summary": "detailed", "mode": "pro", "context": "all_turns"},) +
      %("include": ["file_search_call.results", "message.output_text.logprobs"],) +
      %("conversation": "conv_1", "truncation": "disabled",) +
      %("context_management": [{"type": "compaction"}],) +
      %("prompt_cache_options": {"comparison_response_id": "resp_0"},) +
      %("background": true, "max_tool_calls": 4, "top_logprobs": 5,) +
      %("access_programs": {"cyber": "daybreak_blue"}}}),
    ))
  end

  # The body leaves the Responses wire writes itself or maps a generation option
  # to (section 6.3 of `TYPED_OPTIONS.md`).
  reserved = %w[
    /model /input /instructions /max_output_tokens /temperature /tool_choice /tools
    /stream /text/format /text/verbosity /reasoning/effort /prompt_cache_options/ttl
    /prompt_cache_options/mode /prompt_cache_retention /service_tier
    /parallel_tool_calls /top_p
  ]

  it "writes no reserved leaf" do
    written = Set(String).new
    reserve_spec_leaves(openai_responses_sections["openai.responses"], "", written)
    written.each do |leaf|
      reserved.each do |owned|
        next unless leaf == owned || leaf.starts_with?("#{owned}/") || owned.starts_with?("#{leaf}/")

        fail "#{leaf} writes the reserved #{owned}"
      end
    end
  end
end

# The JSON pointer of every leaf under `value`: a scalar, an array or an empty
# object.
private def reserve_spec_leaves(value : JSON::Any, at : String, leaves : Set(String)) : Nil
  fields = value.as_h?
  if fields && !fields.empty?
    fields.each { |key, field| reserve_spec_leaves(field, "#{at}/#{key}", leaves) }
  else
    leaves << at
  end
end

describe "OpenAI's provider extension" do
  # The marker's three names are what makes the extension findable: the key the
  # request stores under, the options that answer for it, and the view a reply is
  # read through. The two API names are the sections a route keys by.
  it "names its provider, its options, its extras and its routes alike" do
    StubExt::PROVIDER.should eq("openai")
    Crig::Providers::Registry::ProviderId.catalog(StubExt::PROVIDER).should_not be_nil
    StubExt::Options.new.provider.should eq(StubExt::PROVIDER)

    empty = StubExt::Extras.from_reply("openai.chat", JSON.parse("{}"))
    empty.service_tier.should be_nil
    empty.system_fingerprint.should be_nil
  end

  # Each wire states the route it reads its section by, and reads only that
  # section: the Chat wire sends Chat's fields, the Responses wire its own. The
  # name a wire states and the section its options write must be the same one, or
  # a typed option drops out of the body without an error.
  it "states the route each wire reads its section by" do
    chat_route = openai_chat_wire(Crig::Providers::OpenAI::GPT_4_1_MINI).describe.api.not_nil!
    responses_route = openai_responses_wire(Crig::Providers::OpenAI::GPT_4_1_MINI).describe.api.not_nil!
    chat_route.should eq("openai.chat")
    responses_route.should eq("openai.responses")
    StubOptions.new.chat(StubChat.new.logprobs(true)).sections.keys.should contain(chat_route)
    StubOptions.new.responses(StubResponses.new.conversation("c")).sections.keys.should contain(responses_route)

    chat = extension_body(
      openai_chat_wire(Crig::Providers::OpenAI::GPT_4_1_MINI),
      StubOptions.new
        .chat(StubChat.new.logprobs(true))
        .responses(StubResponses.new.conversation("conv_1")),
    )
    chat["logprobs"].not_nil!.as_bool.should be_true
    chat["conversation"].should be_nil

    responses = extension_body(
      openai_responses_wire(Crig::Providers::OpenAI::GPT_4_1_MINI),
      StubOptions.new
        .chat(StubChat.new.logprobs(true))
        .responses(StubResponses.new.conversation("conv_1")),
    )
    responses["conversation"].not_nil!.as_s.should eq("conv_1")
    responses["logprobs"].should be_nil
  end
end

# A stream's `raw` is the unary document (Phase 5's one `raw` shape), so a
# streamed reply's extras read as the unary reply of the same turn's do.
describe "OpenAI's extras on both transports" do
  it "reads the same extras from a recorded stream and its unary answer" do
    streamed = extension_streamed_reply(
      openai_chat_wire("gpt-4.1-nano"),
      extension_recorded_stream("openai/raw_stream_capture_matrix/chat_stream_raw_round_trips_typed"),
    ).extras(StubExt::PROVIDER, StubExtras).not_nil!
    unary = extension_reply(
      openai_chat_wire("gpt-4.1-nano"),
      extension_recorded_reply("openai/raw_capture_matrix/chat_raw_round_trips_typed"),
    ).extras(StubExt::PROVIDER, StubExtras).not_nil!

    streamed.should eq(unary)
    streamed.service_tier.should eq("default")
  end
end

# The provider-name constant (upstream `providers/openai/mod.rs::PROVIDER_NAME`):
# the extension marker and the OpenAI dialect both spell it.
describe Crig::Providers::OpenAI::PROVIDER_NAME do
  it "is the name the extension and the dialect report" do
    Crig::Providers::OpenAI::PROVIDER_NAME.should eq("openai")
    Crig::Providers::OpenAI::Extension::PROVIDER.should eq(Crig::Providers::OpenAI::PROVIDER_NAME)
    Crig::Providers::OpenAI::Wire::Dialects::OPENAI.name.should eq(Crig::Providers::OpenAI::PROVIDER_NAME)
  end
end
