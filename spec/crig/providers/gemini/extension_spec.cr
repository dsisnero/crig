require "../../../spec_helper"

# Ported from `providers/gemini/extension/tests.rs` (upstream v0.44 #2750): each
# Gemini provider option reaches the body of the route that reads it, and the
# extras read either route's reply. The base builder is empty because these cells
# are about the provider layer — what it contributes to a body, and what it must
# not touch; the wire's own encode is what a cell reads when the assertion is
# about the request or a mapped option.
#
# Six upstream cells are not whole here, because the wire that would complete
# them is Phase 9's (the Gemini family's `map_options`, the body's
# `safetySettings: null`, the `agent`/`model` choice, `continues_stored` and the
# resume wire's refusal). Each registered row says so, and the half that is the
# provider layer's is ported under its own name:
# `include_thoughts_joins_the_mapped_thinking_config`,
# `generation_config_merges_with_the_request_fields`,
# `safety_settings_replace_the_null`, `agent_replaces_model`,
# `previous_interaction_id_lands_and_continues_stored`,
# `a_resumed_interaction_refuses_provider_options`.

private alias GE = Crig::Providers::Gemini::Extension
private alias Gemini = Crig::Providers::Gemini

private GEMINI_REST_API         = "gemini.generate_content"
private GEMINI_INTERACTIONS_API = "gemini.interactions"

private def gemini_rest(model : String = Gemini::GEMINI_2_5_FLASH)
  Gemini::GeminiConfig.new("k").completion(model)
end

private def gemini_interactions(model : String = Gemini::GEMINI_2_5_FLASH)
  Gemini::GeminiConfig.new("k").interactions(model)
end

# The body the provider layer writes on `wire` for `options`.
private def gemini_body(
  wire,
  options : GE::GeminiOptions,
  additional_params : JSON::Any? = nil,
) : Crig::Completion::Options::FinalBody
  extension_body(wire, options, additional_params)
end

# The GenerateContent body for `config`, as the nested section form writes it.
private def gemini_generate(config : GE::GenerationConfig) : Crig::Completion::Options::FinalBody
  gemini_body(gemini_rest, GE::GeminiOptions.new.generate_content(GE::GenerateContentOptions.new.generation_config(config)))
end

# The Interactions body for `section`, as the nested section form writes it.
private def gemini_interact(section : GE::InteractionsOptions) : Crig::Completion::Options::FinalBody
  gemini_body(gemini_interactions, GE::GeminiOptions.new.interactions(section))
end

private def gemini_json(value : Crig::Completion::Options::FinalBody?, pointer : String = "") : String?
  value.try(&.pointer(pointer)).try(&.to_json)
end

describe "Gemini's provider extension" do
  it "names its provider, its options, its extras and its two routes" do
    GE::PROVIDER.should eq("gcp.gemini")
    Crig::Providers::Registry::ProviderId.catalog(GE::PROVIDER).should_not be_nil
    GE::Options.new.provider.should eq(GE::PROVIDER)

    # Each wire states the API its section is keyed by; the extras read the
    # route the wire reports and refuse any other.
    gemini_rest.describe.api.should eq(GEMINI_REST_API)
    gemini_interactions.describe.api.should eq(GEMINI_INTERACTIONS_API)
    GE::Extras.from_reply(gemini_rest.describe.api.not_nil!, JSON.parse("{}")).should_not be_nil
    expect_raises(JSON::ParseException) do
      GE::Extras.from_reply("openai.chat", JSON.parse("{}"))
    end
  end

  # `false` is a set value: the API's default is to store nothing, so asking for
  # `false` must be written.
  it "sends store on both routes" do
    options = GE::GeminiOptions.new.store(false)
    gemini_body(gemini_rest, options)["store"].not_nil!.as_bool.should be_false
    gemini_body(gemini_interactions, options)["store"].not_nil!.as_bool.should be_false
  end

  it "sends labels on both routes" do
    options = GE::GeminiOptions.new.label("team", "rig")
    gemini_body(gemini_rest, options)["labels"].not_nil!.to_json.should eq(%({"team":"rig"}))
    gemini_body(gemini_interactions, options)["labels"].not_nil!.to_json.should eq(%({"team":"rig"}))
  end

  # The typed `includeThoughts` sits beside the budget a `Reasoning` option maps
  # into the same `thinkingConfig`, which is what the merge's deep object merge
  # gives. The mapped budget itself is Phase 9's.
  it "writes include_thoughts into the thinkingConfig the request also writes" do
    options = GE::GeminiOptions.new.generate_content(
      GE::GenerateContentOptions.new.generation_config(
        GE::GenerationConfig.new.include_thoughts(true),
      ),
    )
    body = Crig::Completion::Options::FinalBody.request_params(gemini_rest, extension_request(options)) do |_input|
      # What the wire's base writes for `Reasoning::Budget(1024)`.
      {"generationConfig" => JSON.parse(%({"thinkingConfig": {"thinkingBudget": 1024}}))}
    end
    body["generationConfig"].not_nil!.to_json.should eq(
      %({"thinkingConfig":{"thinkingBudget":1024,"includeThoughts":true}}),
    )
  end

  it "sends top_k in generationConfig" do
    gemini_json(gemini_generate(GE::GenerationConfig.new.top_k(40)), "/generationConfig/topK")
      .should eq("40")
  end

  it "sends presence_penalty in generationConfig" do
    gemini_json(gemini_generate(GE::GenerationConfig.new.presence_penalty(0.5)), "/generationConfig/presencePenalty")
      .should eq("0.5")
  end

  it "sends frequency_penalty in generationConfig" do
    gemini_json(gemini_generate(GE::GenerationConfig.new.frequency_penalty(-0.5)), "/generationConfig/frequencyPenalty")
      .should eq("-0.5")
  end

  it "sends response_logprobs in generationConfig" do
    gemini_json(gemini_generate(GE::GenerationConfig.new.response_logprobs(true)), "/generationConfig/responseLogprobs")
      .should eq("true")
  end

  it "sends logprobs in generationConfig" do
    gemini_json(gemini_generate(GE::GenerationConfig.new.logprobs(3)), "/generationConfig/logprobs")
      .should eq("3")
  end

  it "sends candidateCount as one" do
    gemini_json(gemini_generate(GE::GenerationConfig.new.candidate_count(GE::CandidateCount::One)), "/generationConfig/candidateCount")
      .should eq("1")
  end

  it "sends response_modalities in generationConfig" do
    config = GE::GenerationConfig.new.response_modalities(
      [Gemini::ResponseModality::Text, Gemini::ResponseModality::Image],
    )
    gemini_json(gemini_generate(config), "/generationConfig/responseModalities")
      .should eq(%(["TEXT","IMAGE"]))
  end

  it "sends image_config in generationConfig" do
    image = Gemini::ImageConfig.new.aspect_ratio("16:9").image_size("2K")
    gemini_json(gemini_generate(GE::GenerationConfig.new.image_config(image)), "/generationConfig/imageConfig")
      .should eq(%({"aspectRatio":"16:9","imageSize":"2K"}))
  end

  it "sends speech_config in generationConfig" do
    one = GE::SpeechConfig.voice("Kore").language_code("en-US")
    gemini_json(gemini_generate(GE::GenerationConfig.new.speech_config(one)), "/generationConfig/speechConfig")
      .should eq(%({"voiceConfig":{"prebuiltVoiceConfig":{"voiceName":"Kore"}},"languageCode":"en-US"}))

    speakers = GE::SpeechConfig.speakers([{"Joe", "Kore"}, {"Jane", "Puck"}])
    gemini_json(gemini_generate(GE::GenerationConfig.new.speech_config(speakers)), "/generationConfig/speechConfig")
      .should eq(
        %({"multiSpeakerVoiceConfig":{"speakerVoiceConfigs":[) +
        %({"speaker":"Joe","voiceConfig":{"prebuiltVoiceConfig":{"voiceName":"Kore"}}},) +
        %({"speaker":"Jane","voiceConfig":{"prebuiltVoiceConfig":{"voiceName":"Puck"}}}]}}),
      )
  end

  it "sends media_resolution in generationConfig" do
    gemini_json(gemini_generate(GE::GenerationConfig.new.media_resolution(GE::MediaResolution::Low)), "/generationConfig/mediaResolution")
      .should eq(%("MEDIA_RESOLUTION_LOW"))
  end

  it "sends enable_enhanced_civic_answers in generationConfig" do
    options = GE::GeminiOptions.new.generate_content(
      GE::GenerateContentOptions.new.enable_enhanced_civic_answers(true),
    )
    gemini_json(gemini_body(gemini_rest, options), "/generationConfig/enableEnhancedCivicAnswers")
      .should eq("true")
  end

  # The typed entries merge key by key with the ones the request's own fields
  # write into the same object. That the wire puts the request's temperature
  # there is Phase 9's.
  it "merges generationConfig entries with the ones the request's fields write" do
    options = GE::GeminiOptions.new.generate_content(
      GE::GenerateContentOptions.new.generation_config(GE::GenerationConfig.new.top_k(40)),
    )
    body = Crig::Completion::Options::FinalBody.request_params(gemini_rest, extension_request(options)) do |_input|
      {"generationConfig" => JSON.parse(%({"temperature": 0.0}))}
    end
    body["generationConfig"].not_nil!.to_json.should eq(%({"temperature":0.0,"topK":40}))
  end

  # Each setting is written in the GenerateContent spelling. The API reads a
  # `null` `safetySettings` as "no setting"; that the wire sends one is Phase
  # 9's.
  it "sends the safety settings an option names" do
    options = GE::GeminiOptions.new.generate_content(
      GE::GenerateContentOptions.new
        .safety_setting(Gemini::HarmCategory::HarmCategoryHarassment, Gemini::HarmBlockThreshold::BlockOnlyHigh)
        .safety_setting(Gemini::HarmCategory::HarmCategoryJailbreak, Gemini::HarmBlockThreshold::Off),
    )
    gemini_json(gemini_body(gemini_rest, options), "/safetySettings").should eq(
      %([{"category":"HARM_CATEGORY_HARASSMENT","threshold":"BLOCK_ONLY_HIGH"},) +
      %({"category":"HARM_CATEGORY_JAILBREAK","threshold":"OFF"}]),
    )
  end

  # `agent` names the agent to run in place of the model; the section carries
  # both. That the body then leaves `model` out is Phase 9's.
  it "sends the interactions agent and its config" do
    gemini_json(gemini_interact(GE::InteractionsOptions.new.agent("deep-research-pro-preview-12-2025")), "/agent")
      .should eq(%("deep-research-pro-preview-12-2025"))

    section = GE::InteractionsOptions.new.agent_config(
      Gemini::Interactions::AgentConfig.deep_research(Gemini::Interactions::ThinkingSummaries::Auto),
    )
    gemini_json(gemini_interact(section), "/agent_config")
      .should eq(%({"type":"deep-research","thinking_summaries":"auto"}))
    gemini_json(gemini_interact(GE::InteractionsOptions.new.agent_config(Gemini::Interactions::AgentConfig.dynamic)), "/agent_config")
      .should eq(%({"type":"dynamic"}))
  end

  it "sends background at the top" do
    gemini_json(gemini_interact(GE::InteractionsOptions.new.background(true)), "/background").should eq("true")
    # `false` is a set value here too.
    gemini_json(gemini_interact(GE::InteractionsOptions.new.background(false)), "/background").should eq("false")
  end

  # The id continues a stored interaction. That the wire then reports it as
  # continuing is Phase 9's `continues_stored`.
  it "sends previous_interaction_id" do
    gemini_json(gemini_interact(GE::InteractionsOptions.new.previous_interaction_id("v1_abc")), "/previous_interaction_id")
      .should eq(%("v1_abc"))
  end

  # The Interactions route spells the same setting `{"type": …, "threshold": …}`
  # in snake case.
  it "spells interactions safety settings in snake case" do
    section = GE::InteractionsOptions.new.safety_setting(
      Gemini::HarmCategory::HarmCategoryHateSpeech, Gemini::HarmBlockThreshold::BlockLowAndAbove,
    )
    gemini_json(gemini_interact(section), "/safety_settings").should eq(
      %([{"type":"hate_speech","threshold":"block_low_and_above"}]),
    )
  end

  it "sends thinking_summaries in generation_config" do
    section = GE::InteractionsOptions.new.thinking_summaries(Gemini::Interactions::ThinkingSummaries::None)
    gemini_json(gemini_interact(section), "/generation_config").should eq(%({"thinking_summaries":"none"}))
  end

  it "sends interactions speech in generation_config" do
    speech = Gemini::Interactions::SpeechConfig.voice("Kore").language("en-US").speaker("Joe")
    gemini_json(gemini_interact(GE::InteractionsOptions.new.speech(speech)), "/generation_config/speech_config")
      .should eq(%([{"voice":"Kore","language":"en-US","speaker":"Joe"}]))
  end

  # Each route reads its own section and the shared one, never the other
  # route's.
  it "keeps each route's section off the other route" do
    generate_only = GE::GeminiOptions.new.generate_content(
      GE::GenerateContentOptions.new
        .generation_config(GE::GenerationConfig.new.top_k(40))
        .safety_setting(Gemini::HarmCategory::HarmCategoryHarassment, Gemini::HarmBlockThreshold::BlockNone),
    )
    gemini_body(gemini_interactions, generate_only).empty?.should be_true
    Crig::Completion::Options::Merge.provider_layer(gemini_interactions, extension_request(generate_only))
      .fields.should be_empty

    interactions_only = GE::GeminiOptions.new.interactions(
      GE::InteractionsOptions.new
        .background(true)
        .thinking_summaries(Gemini::Interactions::ThinkingSummaries::Auto),
    )
    gemini_body(gemini_rest, interactions_only).empty?.should be_true

    # And the wire's own encode is the same with the other route's entry as
    # without it.
    plain = extension_encoded_body(gemini_rest, extension_request(GE::GeminiOptions.new), Crig::Wire::Mode::Unary)
    typed = extension_encoded_body(gemini_rest, extension_request(interactions_only), Crig::Wire::Mode::Unary)
    typed.should eq(plain)
  end

  # `additional_params` sits above the typed layer, leaf by leaf.
  it "puts raw additional_params above the typed entries" do
    options = GE::GeminiOptions.new.generate_content(
      GE::GenerateContentOptions.new
        .generation_config(GE::GenerationConfig.new.top_k(40).presence_penalty(0.5)),
    )
    body = gemini_body(gemini_rest, options, JSON.parse(%({"generationConfig": {"topK": 3}})))
    gemini_json(body, "/generationConfig/topK").should eq("3")
    gemini_json(body, "/generationConfig/presencePenalty").should eq("0.5")
  end

  # Options that write no field leave the provider with no entry at all.
  it "keeps an options object that sets nothing out of the request" do
    Crig::Completion::Options::ProviderOptions.new.set(GE::GeminiOptions.new).empty?.should be_true
    extension_request(GE::GeminiOptions.new).provider_options.empty?.should be_true
  end

  # Every option set at once writes no leaf a mapped option, the request or
  # either wire owns.
  it "writes no field a reserved leaf or another section holds" do
    options = GE::GeminiOptions.new
      .store(true)
      .label("team", "rig")
      .generate_content(
        GE::GenerateContentOptions.new
          .generation_config(
            GE::GenerationConfig.new
              .include_thoughts(true)
              .top_k(40)
              .presence_penalty(0.5)
              .frequency_penalty(0.5)
              .response_logprobs(true)
              .logprobs(2)
              .candidate_count(GE::CandidateCount::One)
              .response_modalities([Gemini::ResponseModality::Text])
              .image_config(Gemini::ImageConfig.new.aspect_ratio("1:1").image_size("2K"))
              .speech_config(GE::SpeechConfig.voice("Kore"))
              .media_resolution(GE::MediaResolution::High),
          )
          .enable_enhanced_civic_answers(true),
      )
      .interactions(
        GE::InteractionsOptions.new
          .agent("deep-research-pro-preview-12-2025")
          .agent_config(Gemini::Interactions::AgentConfig.dynamic)
          .background(true)
          .previous_interaction_id("v1_abc")
          .safety_setting(Gemini::HarmCategory::HarmCategoryHarassment, Gemini::HarmBlockThreshold::BlockNone)
          .thinking_summaries(Gemini::Interactions::ThinkingSummaries::Auto)
          .speech(Gemini::Interactions::SpeechConfig.new(voice: "Kore")),
      )

    # One section per route, and the shared one, each writing something.
    options.sections.keys.sort!.should eq(
      [Crig::Completion::Options::ProviderOptions::SHARED, GEMINI_INTERACTIONS_API, GEMINI_REST_API].sort!,
    )

    extension_assert_no_reserved_leaf([gemini_rest, gemini_interactions], options)
  end

  # This provider field intentionally replaces a base null; it is not a
  # request-owned knob. Check its real body separately from the reserved walk.
  it "replaces GenerateContent's null safetySettings with the typed provider setting" do
    options = GE::GeminiOptions.new.generate_content(GE::GenerateContentOptions.new.safety_setting(Gemini::HarmCategory::HarmCategoryHarassment, Gemini::HarmBlockThreshold::BlockNone))
    [Crig::Wire::Mode::Unary, Crig::Wire::Mode::Streaming].each do |mode|
      request = extension_request(options)
      body = extension_encoded_body(gemini_rest, request, mode)
      body["safetySettings"].should eq(JSON.parse(%([{"category":"HARM_CATEGORY_HARASSMENT","threshold":"BLOCK_NONE"}])))
    end
  end

  it "reads the generateContent reply's fields" do
    raw = JSON.parse(%({
      "candidates": [{
        "content": {"role": "model", "parts": [{"text": "hi"}]},
        "finishReason": "STOP",
        "finishMessage": "done",
        "safetyRatings": [{"category": "HARM_CATEGORY_HARASSMENT", "probability": "NEGLIGIBLE"}],
        "citationMetadata": {"citationSources": [{"startIndex": 1, "endIndex": 5, "uri": "https://a"}]},
        "groundingMetadata": {
          "webSearchQueries": ["q"],
          "groundingChunks": [{"web": {"uri": "https://b", "title": "B"}}],
          "groundingSupports": [{"segment": {"startIndex": 0, "endIndex": 2, "text": "hi"},
            "groundingChunkIndices": [0], "confidenceScores": [0.9]}]
        },
        "urlContextMetadata": {"urlMetadata": [{"retrievedUrl": "https://c",
          "urlRetrievalStatus": "URL_RETRIEVAL_STATUS_SUCCESS"}]},
        "avgLogprobs": -0.5,
        "logprobsResult": {"chosenCandidates": [{"token": "hi", "logProbability": -0.5}]}
      }],
      "promptFeedback": {"blockReason": "SAFETY"},
      "modelVersion": "gemini-2.5-flash",
      "responseId": "r1",
      "usageMetadata": {"serviceTier": "standard", "promptTokensDetails": [{"modality": "TEXT", "tokenCount": 3}]}
    }))

    extras = GE::Extras.from_reply(GEMINI_REST_API, raw)
    extras.model_version.should eq("gemini-2.5-flash")
    extras.response_id.should eq("r1")
    extras.service_tier.should eq("standard")
    extras.finish_message.should eq("done")
    extras.avg_logprobs.should eq(-0.5)
    extras.prompt_feedback.not_nil!.block_reason.should eq("SAFETY")
    extras.prompt_tokens_details.not_nil!.first.modality.should eq("TEXT")
    extras.prompt_tokens_details.not_nil!.first.token_count.should eq(3)
    extras.safety_ratings.not_nil!.first.probability.should eq("NEGLIGIBLE")
    extras.citation_metadata.not_nil!.citation_sources.first.end_index.should eq(5)
    grounding = extras.grounding_metadata.not_nil!
    grounding.web_search_queries.should eq(["q"])
    grounding.grounding_chunks.not_nil!.first.web.not_nil!.uri.should eq("https://b")
    support = grounding.grounding_supports.not_nil!.first
    support.segment.not_nil!.text.should eq("hi")
    support.grounding_chunk_indices.should eq([0])
    support.confidence_scores.should eq([0.9])
    extras.url_context_metadata.not_nil!.url_metadata.not_nil!.first.retrieved_url.should eq("https://c")
    extras.logprobs_result.not_nil!.chosen_candidates.first.token.should eq("hi")
    extras.id.should be_nil
  end

  # The Interactions route reports its own fields, and reads none of the
  # GenerateContent ones.
  it "reads the interactions reply's fields" do
    raw = JSON.parse(%({
      "id": "v1_abc",
      "status": "completed",
      "service_tier": "standard",
      "created": "2026-10-01T00:00:00Z",
      "updated": "2026-10-01T00:00:01Z",
      "usage": {
        "input_tokens_by_modality": [{"modality": "text", "tokens": 4}],
        "output_tokens_by_modality": [{"modality": "text", "tokens": 2}],
        "cached_tokens_by_modality": [{"modality": "text", "tokens": 1}],
        "grounding_tool_count": [{"type": "google_search", "count": 1, "search_query_count": 2}]
      }
    }))

    extras = GE::Extras.from_reply(GEMINI_INTERACTIONS_API, raw)
    extras.id.should eq("v1_abc")
    extras.status.not_nil!.kind.completed?.should be_true
    extras.service_tier.should eq("standard")
    extras.created.should eq("2026-10-01T00:00:00Z")
    extras.updated.should eq("2026-10-01T00:00:01Z")
    extras.input_tokens_by_modality.not_nil!.first.tokens.should eq(4)
    extras.output_tokens_by_modality.not_nil!.first.tokens.should eq(2)
    extras.cached_tokens_by_modality.not_nil!.first.tokens.should eq(1)
    grounding = extras.grounding_tool_count.not_nil!.first
    grounding.kind.should eq("google_search")
    grounding.count.should eq(1)
    grounding.search_query_count.should eq(2)
    extras.model_version.should be_nil
    extras.response_id.should be_nil
    extras.safety_ratings.should be_nil

    # A status this build does not name still reads, and says what it said.
    unknown = GE::Extras.from_reply(GEMINI_INTERACTIONS_API, JSON.parse(%({"status": "paused"})))
    unknown.status.not_nil!.kind.unknown?.should be_true
    unknown.status.not_nil!.raw.should eq("paused")
  end

  it "refuses a reply from another API" do
    result = expect_raises(JSON::ParseException) do
      GE::Extras.from_reply("openai.chat", JSON.parse("{}"))
    end
    result.message.to_s.should contain("openai.chat")
  end

  # Each field setter equals its nested GenerateContent form, as a value and as
  # the JSON it writes.
  it "makes each field setter equal its nested form" do
    nested = ->(config : GE::GenerationConfig) do
      GE::GeminiOptions.new.generate_content(GE::GenerateContentOptions.new.generation_config(config))
    end
    pairs = [
      {GE::GeminiOptions.new.include_thoughts(false), nested.call(GE::GenerationConfig.new.include_thoughts(false))},
      {GE::GeminiOptions.new.top_k(40), nested.call(GE::GenerationConfig.new.top_k(40))},
      {GE::GeminiOptions.new.presence_penalty(0.5), nested.call(GE::GenerationConfig.new.presence_penalty(0.5))},
      {GE::GeminiOptions.new.frequency_penalty(0.25), nested.call(GE::GenerationConfig.new.frequency_penalty(0.25))},
      {GE::GeminiOptions.new.response_logprobs(true), nested.call(GE::GenerationConfig.new.response_logprobs(true))},
      {GE::GeminiOptions.new.logprobs(3), nested.call(GE::GenerationConfig.new.logprobs(3))},
      {GE::GeminiOptions.new.candidate_count(GE::CandidateCount::One), nested.call(GE::GenerationConfig.new.candidate_count(GE::CandidateCount::One))},
      {GE::GeminiOptions.new.response_modalities([Gemini::ResponseModality::Text]), nested.call(GE::GenerationConfig.new.response_modalities([Gemini::ResponseModality::Text]))},
      {GE::GeminiOptions.new.media_resolution(GE::MediaResolution::Low), nested.call(GE::GenerationConfig.new.media_resolution(GE::MediaResolution::Low))},
      {
        GE::GeminiOptions.new.store(false).top_k(40).include_thoughts(true),
        GE::GeminiOptions.new.store(false).generate_content(
          GE::GenerateContentOptions.new.generation_config(
            GE::GenerationConfig.new.top_k(40).include_thoughts(true),
          ),
        ),
      },
    ]
    pairs.each do |(short, long)|
      short.sections.should eq(long.sections)
      short.sections[GEMINI_REST_API].as_h.not_nil!.empty?.should be_false
    end
  end

  # A field setter keeps the other entries and the safety settings of the
  # GenerateContent section, and the section setter replaces them.
  it "composes a field setter with the section" do
    section = GE::GenerateContentOptions.new
      .safety_setting(Gemini::HarmCategory::HarmCategoryHarassment, Gemini::HarmBlockThreshold::BlockNone)
      .generation_config(GE::GenerationConfig.new.top_k(5))
    options = GE::GeminiOptions.new.generate_content(section).include_thoughts(true)
    options.generate_content.safety_settings.size.should eq(1)
    options.generate_content.generation_config.not_nil!.common.top_k.should eq(5)
    options.generate_content.generation_config.not_nil!.common.thinking_config.not_nil!.include_thoughts.should be_true

    replaced = GE::GeminiOptions.new.top_k(1).generate_content(section)
    replaced.generate_content.generation_config.not_nil!.common.top_k.should eq(5)
    replaced.generate_content.generation_config.not_nil!.common.thinking_config.should be_nil
  end
end
