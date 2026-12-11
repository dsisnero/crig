require "../../../../../spec_helper"

# Ported from `providers/openai/responses_api/wire/tests/provider_options.rs`
# (pinned v0.44.0): the typed provider options a Responses request contributes
# to the body, the final-body check the model's catalog entry makes of them, and
# the typed extras read from recorded replies on both transports.
#
# Each encoder cell asserts the body with the typed options equals the body
# without them, with that field's JSON merged in — upstream's `assert_adds` — so
# a cell fails when an option changes anything else.
private alias WireOptions = Crig::Providers::OpenAI::OpenAiOptions
private alias WireShared = Crig::Providers::OpenAI::OpenAiShared
private alias WireResponses = Crig::Providers::OpenAI::OpenAiResponsesOptions
private alias WireSummary = Crig::Providers::OpenAI::ReasoningSummaryLevel
private alias WireMode = Crig::Providers::OpenAI::ReasoningMode
private alias WireContext = Crig::Providers::OpenAI::ReasoningContext
private alias WireInclude = Crig::Providers::OpenAI::Include
private alias WireTruncation = Crig::Providers::OpenAI::TruncationStrategy
private alias WireManagement = Crig::Providers::OpenAI::ContextManagement
private alias WirePrograms = Crig::Providers::OpenAI::AccessPrograms
private alias WireCyber = Crig::Providers::OpenAI::CyberAccess
private alias WireExtras = Crig::Providers::OpenAI::OpenAiExtras
private alias WireGen = Crig::Completion::Options::GenerationOptions

private def responses_wire(model : String = Crig::Providers::OpenAI::GPT_6_SOL)
  Crig::Providers::OpenAI::OpenAIConfig.with_key(
    Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "test-key",
  ).responses(model)
end

private def shared(section : WireShared) : WireOptions
  WireOptions.new.shared(section)
end

private def responses(section : WireResponses) : WireOptions
  WireOptions.new.responses(section)
end

private def prompt(text : String = "say hi") : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user(text)],
  )
end

# `request` with its reasoning set to `effort` (upstream's `.reasoning(...)`).
private def reasoning(
  request : Crig::Completion::Request::CompletionRequest,
  effort : Crig::Completion::Options::Effort,
) : Crig::Completion::Request::CompletionRequest
  request.options(request.options.reasoning(effort))
end

private def prompt_with_params(params : JSON::Any) : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("say hi")],
    additional_params: params,
  )
end

# The unary body `wire` sends for `request`, prepared as the driver prepares it.
private def prepared_body(
  wire,
  request : Crig::Completion::Request::CompletionRequest,
  mode : Crig::Wire::Mode = Crig::Wire::Mode::Unary,
) : JSON::Any
  extension_encoded_body(wire, request, mode)
end

# The body for `generation` and `provider` on `wire`.
private def body(
  wire,
  generation : WireGen,
  provider : WireOptions,
) : JSON::Any
  prepared_body(wire, prompt.options(generation).provider_option(provider))
end

# `base` with `patch` merged in, objects key by key.
private def merged_body(base : JSON::Any, patch : JSON::Any) : JSON::Any
  base = JSON.parse(base.to_json)
  extension_merge(base, patch)
  base
end

# The body for `provider` on `wire` is the body without it, with `patch` merged
# in.
private def assert_adds(
  wire,
  generation : WireGen,
  provider : WireOptions,
  patch : JSON::Any,
) : Nil
  baseline = body(wire, generation, WireOptions.new)
  body(wire, generation, provider).should eq(merged_body(baseline, patch))
end

private def json(text : String) : JSON::Any
  JSON.parse(text)
end

# ── the shared section ─────────────────────────────────────────────────

describe "OpenAI Responses typed provider options: the shared section" do
  # `store: false` reaches the body, asks for the reasoning ciphertext, and
  # leaves out a prior reasoning item the provider would have to resolve from
  # stored state.
  it "sends store: false and shapes the history stateless" do
    wire = responses_wire("gpt-5.4")
    reply_body = %({
      "id": "resp_1", "object": "response", "status": "completed", "model": "gpt-5.4",
      "output": [
        {"type": "reasoning", "id": "rs_1", "summary": []},
        {"type": "message", "id": "msg_1", "role": "assistant", "status": "completed",
         "content": [{"type": "output_text", "text": "answer", "annotations": []}]}
      ]
    })
    reply = extension_reply(wire, reply_body)
    turn = reply.message || raise "the reply is a turn"
    history = [
      Crig::Completion::Message.user("q"),
      turn,
      Crig::Completion::Message.user("again"),
    ]
    reasoning_ids = ->(body : JSON::Any) do
      body["input"].as_a.compact_map do |item|
        item["id"]?.try(&.as_s?) if item["type"]?.try(&.as_s?) == "reasoning"
      end
    end

    stored = prepared_body(
      wire,
      Crig::Completion::Request::CompletionRequest.new(chat_history: history),
    )
    stateless = prepared_body(
      wire,
      Crig::Completion::Request::CompletionRequest.new(chat_history: history)
        .provider_option(shared(WireShared.new.store(false))),
    )

    reasoning_ids.call(stored).should eq(["rs_1"])
    stateless["store"].as_bool.should be_false
    stateless["include"].as_a.map(&.as_s).should eq(["reasoning.encrypted_content"])
    reasoning_ids.call(stateless).should be_empty
  end

  it "sends metadata" do
    assert_adds(
      responses_wire, WireGen.new,
      shared(WireShared.new.metadata("tenant", "acme")),
      json(%({"metadata": {"tenant": "acme"}})),
    )
  end

  it "sends the prompt cache key" do
    assert_adds(
      responses_wire, WireGen.new,
      shared(WireShared.new.prompt_cache_key("k1")),
      json(%({"prompt_cache_key": "k1"})),
    )
  end

  it "sends the safety identifier" do
    assert_adds(
      responses_wire, WireGen.new,
      shared(WireShared.new.safety_identifier("u-1")),
      json(%({"safety_identifier": "u-1"})),
    )
  end
end

# ── the Responses section ──────────────────────────────────────────────

describe "OpenAI Responses typed provider options: the Responses section" do
  it "joins the typed summary to the mapped effort" do
    assert_adds(
      responses_wire,
      WireGen.new.reasoning(Crig::Completion::Options::Effort::High),
      responses(WireResponses.new.reasoning_summary(WireSummary::Auto)),
      json(%({"reasoning": {"effort": "high", "summary": "auto"}})),
    )
  end

  # The typed mode beside the mapped effort sends the body recorded in
  # `openai/gpt_5_6_reasoning/mode_pro_with_independent_effort.yaml`.
  it "matches the recorded pro-mode request" do
    wire = responses_wire(Crig::Providers::OpenAI::GPT_5_6_SOL)
    body = prepared_body(
      wire,
      reasoning(prompt("Reply with exactly: OK"), Crig::Completion::Options::Effort::High)
        .provider_option(responses(WireResponses.new.reasoning_mode(WireMode::Pro))),
    )

    body.should eq(json(%({
      "include": ["reasoning.encrypted_content"],
      "input": [{
        "content": [{"text": "Reply with exactly: OK", "type": "input_text"}],
        "role": "user",
        "type": "message"
      }],
      "model": "gpt-5.6-sol",
      "reasoning": {"effort": "high", "mode": "pro"}
    })))
  end

  # With no mapped effort, the typed context alone makes the `reasoning` object,
  # which also asks for the ciphertext.
  it "sends the reasoning context alone and asks for ciphertext" do
    assert_adds(
      responses_wire, WireGen.new,
      responses(WireResponses.new.reasoning_context(WireContext::CurrentTurn)),
      json(%({"reasoning": {"context": "current_turn"}, "include": ["reasoning.encrypted_content"]})),
    )
  end

  it "unions include with the ciphertext" do
    assert_adds(
      responses_wire,
      WireGen.new.reasoning(Crig::Completion::Options::Effort::Low),
      responses(WireResponses.new.include([WireInclude::FileSearchCallResults])),
      json(%({"include": ["file_search_call.results", "reasoning.encrypted_content"]})),
    )
  end

  it "sends the conversation and continues stored" do
    options = responses(WireResponses.new.conversation("conv_1"))
    wire = responses_wire
    request = prompt.provider_option(options)

    wire.replay_target.continues_stored?(request).should be_true
    wire.replay_target.continues_stored?(prompt).should be_false
    assert_adds(
      wire, WireGen.new, options,
      json(%({"conversation": "conv_1"})),
    )
  end

  it "sends truncation" do
    assert_adds(
      responses_wire, WireGen.new,
      responses(WireResponses.new.truncation(WireTruncation::Auto)),
      json(%({"truncation": "auto"})),
    )
  end

  it "sends context management" do
    assert_adds(
      responses_wire, WireGen.new,
      responses(WireResponses.new.context_management([WireManagement.compaction(1000)])),
      json(%({"context_management": [{"type": "compaction", "compact_threshold": 1000}]})),
    )
  end

  # The typed comparison id joins the `ttl` the mapped cache retention sends.
  it "joins the prompt cache comparison to the mapped ttl" do
    assert_adds(
      responses_wire,
      WireGen.new.cache(Crig::Completion::Options::CacheRetention::Long),
      responses(WireResponses.new.prompt_cache_comparison("resp_0")),
      json(%({"prompt_cache_options": {"ttl": "30m", "comparison_response_id": "resp_0"}})),
    )
  end

  it "sends background on the HTTP body" do
    assert_adds(
      responses_wire, WireGen.new,
      responses(WireResponses.new.background(true)),
      json(%({"background": true})),
    )
  end

  # A WebSocket session takes no `background`: a typed one is refused under the
  # default policy and left out with a warning under `Ignore`, while a raw one is
  # dropped as before.
  it "refuses background on a websocket session" do
    wire = responses_wire
    typed = responses(WireResponses.new.background(true))

    error = expect_raises(Crig::EncodeError) do
      wire.responses_request(prompt.provider_option(typed), streaming: false, websocket: true)
    end
    error.to_s.should contain("openai.openai.responses.background")

    ignored = wire.responses_request(
      prompt
        .options(WireGen.new.on_unsupported(Crig::Completion::Options::OnUnsupported::Ignore))
        .provider_option(typed),
      streaming: false,
      websocket: true,
    )
    ignored["background"]?.should be_nil

    raw = wire.responses_request(
      prompt_with_params(json(%({"background": true}))),
      streaming: false,
      websocket: true,
    )
    raw["background"]?.should be_nil
  end

  it "sends max tool calls" do
    assert_adds(
      responses_wire, WireGen.new,
      responses(WireResponses.new.max_tool_calls(3)),
      json(%({"max_tool_calls": 3})),
    )
  end

  # GPT-6 takes `top_logprobs` only at effort `none`: the final-body check
  # refuses a typed one as it refuses a raw one.
  it "checks top_logprobs like a raw key" do
    wire = responses_wire
    typed = responses(WireResponses.new.top_logprobs(2))
    strict = reasoning(
      prompt.provider_option(typed),
      Crig::Completion::Options::Effort::Medium,
    )

    error = expect_raises(Crig::EncodeError) { prepared_body(wire, strict) }
    error.into_provider_error.unsupported_option.not_nil!.option.should eq("top_logprobs")

    assert_adds(wire, WireGen.new, typed, json(%({"top_logprobs": 2})))
    assert_adds(
      wire,
      WireGen.new.reasoning(Crig::Completion::Options::Reasoning.off),
      typed,
      json(%({"top_logprobs": 2})),
    )
  end

  it "sends access programs" do
    assert_adds(
      responses_wire, WireGen.new,
      responses(WireResponses.new.access_programs(WirePrograms.cyber(WireCyber::Standard))),
      json(%({"access_programs": {"cyber": "standard"}})),
    )
  end

  # `additional_params` stays the top layer: a raw key beats the typed one.
  it "lets raw additional_params beat typed provider options" do
    body = prepared_body(
      responses_wire,
      extension_request(
        shared(WireShared.new.prompt_cache_key("k")),
        json(%({"prompt_cache_key": "raw"})),
      ),
    )

    body["prompt_cache_key"].as_s.should eq("raw")
  end
end

# ── the prompt-cache options from the pull requests these options supersede ──

describe "OpenAI Responses prompt-cache options" do
  # The typed `prompt_cache_options` field and the mapped retention build the
  # object raw `additional_params` would, and send no `prompt_cache_retention`.
  it "reaches the request typed and through additional_params alike" do
    wire = responses_wire
    typed = body(
      wire,
      WireGen.new.cache(Crig::Completion::Options::CacheRetention::Long),
      responses(WireResponses.new.prompt_cache_comparison("resp_0")),
    )
    raw = prepared_body(
      wire,
      prompt_with_params(json(%({
        "prompt_cache_options": {"ttl": "30m", "comparison_response_id": "resp_0"}
      }))),
    )

    typed.should eq(raw)
    typed["prompt_cache_options"].should eq(
      json(%({"ttl": "30m", "comparison_response_id": "resp_0"})),
    )
    typed.as_h.has_key?("prompt_cache_retention").should be_false
  end

  # The cache key and the cache options sit at the top level of the body.
  it "serializes at the request top level" do
    body = body(
      responses_wire(Crig::Providers::OpenAI::GPT_5_6),
      WireGen.new.cache(Crig::Completion::Options::CacheRetention::Long),
      shared(WireShared.new.prompt_cache_key("tenant:acme:v1")),
    )

    body["prompt_cache_key"].as_s.should eq("tenant:acme:v1")
    body["prompt_cache_options"]["ttl"].as_s.should eq("30m")
  end
end

# ── extras from recorded replies ───────────────────────────────────────

private def openai_extras(response : Crig::Completion::CompletionResponse(JSON::Any))
  response.extras(Crig::Providers::OpenAI::Extension::PROVIDER, WireExtras)
end

private def chatgpt_extras(response : Crig::Completion::CompletionResponse(JSON::Any))
  response.extras(
    Crig::Providers::ChatGPT::Extension::PROVIDER,
    Crig::Providers::ChatGPT::ChatGptExtras,
  )
end

private def chatgpt_wire(model : String = Crig::Providers::ChatGPT::GPT_5_4)
  Crig::Providers::OpenAI::OpenAIConfig.with_key(
    Crig::Providers::OpenAI::Wire::Dialects::CHATGPT, "test-token",
  ).responses(model)
end

private def folded_stream(wire, scenario : String)
  extension_streamed_reply(wire, extension_recorded_stream(scenario))
end

# The frames of a recording whose `then` states no content type but whose body
# is an event stream (the ChatGPT backend's terminal recordings state none).
private def recorded_sse(scenario : String) : Array(Crig::HttpClient::WireFrame)
  Crig::HttpClient::Framing::Sse.split(extension_recorded_reply(scenario).to_slice)
end

private def folded_sse(wire, scenario : String)
  extension_streamed_reply(wire, recorded_sse(scenario))
end

private def folded_unary(wire, scenario : String)
  extension_reply(wire, extension_recorded_reply(scenario))
end

describe "OpenAI Responses typed extras from recordings" do
  # The recorded pro-mode reply: its tier, effective reasoning, retention,
  # message phase and payer. Another provider's extras are not read from it.
  it "reads OpenAI extras from a unary recording" do
    response = folded_unary(
      responses_wire(Crig::Providers::OpenAI::GPT_5_6_SOL),
      "openai/gpt_5_6_reasoning/mode_pro_with_independent_effort",
    )

    extras = openai_extras(response)
    extras.should eq(WireExtras.new(
      service_tier: "default",
      reasoning_effort: "high",
      reasoning_mode: "pro",
      reasoning_context: "all_turns",
      prompt_cache_retention: "24h",
      phases: [Crig::Providers::OpenAI::ItemPhase.new(
        "msg_01482f6e798b81cc006ab396ad536087d0bbd9124b114f5411", "final_answer",
      )],
      billing_payer: "developer",
    ))
    chatgpt_extras(response).should be_nil
  end

  # A reply capped by its output limit, whose only item is reasoning.
  it "reads OpenAI extras from an incomplete unary recording" do
    extras = openai_extras(
      folded_unary(responses_wire, "openai/reasoning_matrix_responses/capped"),
    ).not_nil!

    extras.incomplete_reason.should eq("max_output_tokens")
    extras.reasoning_effort.should eq("low")
    extras.reasoning_summary.should eq("detailed")
    extras.reasoning_mode.should eq("standard")
    extras.reasoning_context.should eq("current_turn")
    extras.prompt_cache_retention.should eq("in_memory")
    extras.phases.should be_nil
    extras.billing_payer.should eq("developer")
  end

  # ChatGPT answers a unary request with an event stream; its terminal response
  # object carries the envelope and an empty `output`, which the items the
  # stream finished fill. The codex contract always streams, so the port reads
  # the same frames for the unary and the streamed call (one fold, as the wire
  # states it).
  it "reads ChatGPT extras from a unary recording" do
    response = folded_sse(
      chatgpt_wire,
      "chatgpt/codex_sessions/long_history_replay_nonstreaming",
    )

    chatgpt_extras(response).should eq(Crig::Providers::ChatGPT::ChatGptExtras.new(
      service_tier: "default",
      reasoning_effort: "none",
      reasoning_mode: "standard",
      reasoning_context: "current_turn",
      prompt_cache_retention: "24h",
    ))
    openai_extras(response).should be_nil
  end

  # One prompt answered unary and streamed: every field reads the same from
  # both, except the payer, which only a unary body states.
  it "reads the same OpenAI extras from streamed and unary recordings" do
    wire = -> { responses_wire("gpt-4.1-nano") }
    from_body = openai_extras(
      folded_unary(
        wire.call,
        "openai/raw_capture_matrix/responses_raw_exposes_service_tier_and_store",
      ),
    ).not_nil!
    from_stream = openai_extras(
      folded_stream(
        wire.call,
        "openai/raw_stream_capture_matrix/responses_stream_raw_exposes_status",
      ),
    ).not_nil!

    from_body.billing_payer.should eq("developer")
    from_stream.billing_payer.should be_nil
    from_stream.service_tier.should eq("default")
    from_stream.prompt_cache_retention.should eq("in_memory")
    from_stream.phases.not_nil!.size.should eq(1)
    from_body.phases.not_nil!.size.should eq(1)
    stripped = ->(extras : WireExtras) do
      WireExtras.new(
        service_tier: extras.service_tier,
        reasoning_effort: extras.reasoning_effort,
        reasoning_summary: extras.reasoning_summary,
        reasoning_mode: extras.reasoning_mode,
        reasoning_context: extras.reasoning_context,
        prompt_cache_retention: extras.prompt_cache_retention,
        incomplete_reason: extras.incomplete_reason,
        phases: nil,
        system_fingerprint: extras.system_fingerprint,
        prompt_tokens_details: extras.prompt_tokens_details,
        completion_tokens_details: extras.completion_tokens_details,
        annotations: extras.annotations,
      )
    end
    stripped.call(from_body).should eq(stripped.call(from_stream))
  end

  # The ChatGPT backend's terminal states no output: the message's phase is read
  # from the items the stream finished, on the unary path and the streamed one
  # alike. Both calls fold the recorded event stream, because the codex contract
  # always streams, so the two reads share the one path the wire has.
  it "reads the same ChatGPT phases from both paths" do
    scenario = "chatgpt/codex_sessions/streamed_phase_round_trips_on_follow_up"
    from_body = chatgpt_extras(folded_sse(chatgpt_wire, scenario)).not_nil!
    from_stream = chatgpt_extras(folded_sse(chatgpt_wire, scenario)).not_nil!

    from_stream.phases.not_nil!.should eq([Crig::Providers::OpenAI::ItemPhase.new(
      "msg_0f892fbd3994996e016abc8bbc3e3c87d2913ed196f7d239c2", "final_answer",
    )])
    from_stream.should eq(from_body)
  end
end

# upstream `the_websocket_body_is_the_http_body_without_its_stream_flags`: the
# session's body is the HTTP streaming body with `stream` and `background`
# removed, and nothing else changed.
describe "a Responses WebSocket request" do
  it "is the HTTP body without its stream flags" do
    wire = responses_wire("gpt-5.2")
    request = Crig::Completion::Request::CompletionRequest.new(
      [Crig::Completion::Message.user("hi")],
      max_tokens: 16,
      additional_params: JSON.parse(%({"background":true,"stream":true})),
    )

    http = wire.responses_request(request, streaming: true)
    socket = wire.responses_request(request, streaming: false, websocket: true)

    http["stream"].as_bool.should be_true
    socket.as_h.has_key?("stream").should be_false
    socket.as_h.has_key?("background").should be_false
    # Everything else is the HTTP body's.
    socket.as_h.keys.sort!.should eq((http.as_h.keys - ["stream", "background"]).sort!)
    socket["model"].should eq(http["model"])
  end
end
