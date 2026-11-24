require "../../../spec_helper"

# Ported from `providers/anthropic/extension/tests.rs` (upstream v0.44 #2750):
# Anthropic's options as the body the merge writes on the Messages route, and its
# extras read from a built reply. The base builder is empty because these cells
# are about the provider layer — what it contributes to a body, and what it must
# not touch; the wire's own encode is what a cell reads when it is about what the
# request or a mapped option owns.
#
# Three upstream cells are not whole here, and each says where its other half
# lives:
# * `task_budget_merges_into_output_config` joins the mapped `effort`, which is
#   Phase 10's `map_options`;
# * `a_typed_container_replaces_the_history_container` sends the history's
#   container first, which needs the reply's `container` kept as an opaque
#   assistant block (Phase 6) and the body builder reading it (Phase 10);
# * `extras_are_none_for_another_provider_and_an_error_for_another_route` needs
#   the response's `ReplyExtras` door, which is Phase 5's.

private alias AnthropicOptions = Crig::Providers::Anthropic::AnthropicOptions
private alias AnthropicShared = Crig::Providers::Anthropic::AnthropicShared
private alias AnthropicExtras = Crig::Providers::Anthropic::AnthropicExtras
private alias AnthropicExtension = Crig::Providers::Anthropic::Extension
private alias AnthropicGeo = Crig::Providers::Anthropic::InferenceGeo
private alias AnthropicSpeed = Crig::Providers::Anthropic::Speed
private alias AnthropicTaskBudget = Crig::Providers::Anthropic::TaskBudget
private alias AnthropicFallbacks = Crig::Providers::Anthropic::Fallbacks
private alias AnthropicContainer = Crig::Providers::Anthropic::ContainerParam
private alias AnthropicSkill = Crig::Providers::Anthropic::Skill
private alias AnthropicSkillKind = Crig::Providers::Anthropic::SkillKind
private alias AnthropicContext = Crig::Providers::Anthropic::ContextManagement
private alias AnthropicMcpServer = Crig::Providers::Anthropic::McpServer
private alias AnthropicStopDetails = Crig::Providers::Anthropic::StopDetails
private alias AnthropicClaude = Crig::Providers::Anthropic

private ANTHROPIC_MESSAGES_API = "anthropic.messages"

private def anthropic_wire(model : String = AnthropicClaude::CLAUDE_HAIKU_4_5)
  AnthropicClaude::AnthropicConfig.with_key(
    AnthropicClaude::Wire::Dialects::ANTHROPIC, "sk-test",
  ).completion(model)
end

# The body the provider layer writes on `wire` for `options`.
private def anthropic_body(
  options : AnthropicOptions,
  model : String = AnthropicClaude::CLAUDE_HAIKU_4_5,
  additional_params : JSON::Any? = nil,
) : Crig::Completion::Options::FinalBody
  extension_body(anthropic_wire(model), options, additional_params)
end

# The name a refusal states for `request` on `wire`.
private def anthropic_refused(
  options : AnthropicOptions,
  model : String,
) : String
  request = extension_request(options)
  error = expect_raises(Crig::EncodeError) do
    Crig::Completion::Options::Merge.check(anthropic_wire(model), request)
  end
  error.into_provider_error.unsupported_option.not_nil!.option
end

# A Messages reply with `content` and `usage`, and `extra` merged in.
private def anthropic_reply(content : String, usage : String, extra : String = "{}") : JSON::Any
  fields = {
    "type"          => JSON::Any.new("message"),
    "id"            => JSON::Any.new("msg_1"),
    "model"         => JSON::Any.new(AnthropicClaude::CLAUDE_OPUS_5_5),
    "role"          => JSON::Any.new("assistant"),
    "content"       => JSON.parse(content),
    "stop_reason"   => JSON::Any.new("end_turn"),
    "stop_sequence" => JSON::Any.new(nil),
    "usage"         => JSON.parse(usage),
  }
  JSON.parse(extra).as_h.each { |key, value| fields[key] = value }
  JSON::Any.new(fields)
end

describe "Anthropic's provider extension" do
  it "names its provider, its options, its extras and its API" do
    AnthropicExtension::PROVIDER.should eq("anthropic")
    Crig::Providers::Registry::ProviderId.catalog(AnthropicExtension::PROVIDER).should_not be_nil
    AnthropicExtension::Options.new.provider.should eq(AnthropicExtension::PROVIDER)

    # The extras read the route the wire reports, which is the one they refuse
    # another document for. Both sides spell it, as upstream's `MESSAGES_API`
    # does; a constant would be read as a model id by Guarantee 4's walk.
    anthropic_wire.describe.api.should eq(ANTHROPIC_MESSAGES_API)
    AnthropicExtras.from_reply(anthropic_wire.describe.api.not_nil!, JSON.parse("{}"))
      .should_not be_nil
    expect_raises(JSON::ParseException) do
      AnthropicExtras.from_reply("openai.chat", JSON.parse("{}"))
    end
  end

  it "sends top_k at the top level" do
    anthropic_body(AnthropicOptions.new.top_k(40))["top_k"].not_nil!.as_i.should eq(40)
  end

  # A model that fixes its sampling takes no `top_k`: refused by name under
  # `Error`, left out under `Ignore`.
  it "refuses top_k on a model that fixes its sampling" do
    anthropic_refused(AnthropicOptions.new.top_k(40), AnthropicClaude::CLAUDE_OPUS_4_8)
      .should eq("anthropic.*.top_k")

    request = extension_request(AnthropicOptions.new.top_k(40)).options(
      Crig::Completion::Options::GenerationOptions.new.on_unsupported(
        Crig::Completion::Options::OnUnsupported::Ignore,
      ),
    )
    body = Crig::Completion::Options::FinalBody.request_params(
      anthropic_wire(AnthropicClaude::CLAUDE_OPUS_4_8), request,
    ) { |_input| {} of String => JSON::Any }
    body["top_k"].should be_nil
  end

  it "sends metadata_user_id under metadata" do
    body = anthropic_body(AnthropicOptions.new.metadata_user_id("u-1"))
    body["metadata"].not_nil!.as_h.not_nil!["user_id"].as_s.should eq("u-1")
  end

  # The one spelling rule every wire serving Claude reads its facts through:
  # direct, through a gateway, through a cloud vendor, or dated.
  it "resolves a Claude model however the serving API spells it" do
    AnthropicClaude.claude_spec(AnthropicClaude::CLAUDE_OPUS_4_8).not_nil!.id.should eq("claude-opus-4-8")
    AnthropicClaude.claude_spec("anthropic/claude-opus-4.8").not_nil!.id.should eq("claude-opus-4-8")
    AnthropicClaude.claude_spec("us.anthropic.claude-opus-4-8-v1:0").not_nil!.id.should eq("claude-opus-4-8")
    AnthropicClaude.claude_spec("claude-opus-4-8-20260101").not_nil!.id.should eq("claude-opus-4-8")
    AnthropicClaude.claude_spec("claude-unlisted-9").should be_nil
  end

  # A request that names its own model is refused by that model, and a model the
  # catalog does not list is sent everything.
  it "refuses by the model the request names" do
    request = Crig::Completion::Request::CompletionRequest.new(
      [Crig::Completion::Message.user("hi")],
      model: AnthropicClaude::CLAUDE_OPUS_4_8,
    ).provider_option(AnthropicOptions.new.top_k(40))
    error = expect_raises(Crig::EncodeError) do
      Crig::Completion::Options::Merge.check(anthropic_wire, request)
    end
    error.into_provider_error.unsupported_option.not_nil!.option.should eq("anthropic.*.top_k")

    unlisted = Crig::Completion::Request::CompletionRequest.new(
      [Crig::Completion::Message.user("hi")],
      model: "claude-unlisted-9",
    ).provider_option(AnthropicOptions.new.top_k(40))
    Crig::Completion::Options::Merge.check(anthropic_wire, unlisted).should be_nil
  end

  it "sends inference_geo" do
    {AnthropicGeo::Us => "us", AnthropicGeo::Global => "global"}.each do |geo, word|
      anthropic_body(AnthropicOptions.new.inference_geo(geo))["inference_geo"]
        .not_nil!.as_s.should eq(word)
    end
  end

  # Fast mode is sent on the models that offer it and refused on a listed model
  # that does not; the standard speed goes anywhere.
  it "sends speed where the model offers it" do
    anthropic_body(AnthropicOptions.new.speed(AnthropicSpeed::Fast), AnthropicClaude::CLAUDE_OPUS_5_5)["speed"]
      .not_nil!.as_s.should eq("fast")

    anthropic_refused(AnthropicOptions.new.speed(AnthropicSpeed::Fast), AnthropicClaude::CLAUDE_SONNET_5_5)
      .should eq("anthropic.*.speed")

    anthropic_body(AnthropicOptions.new.speed(AnthropicSpeed::Standard), AnthropicClaude::CLAUDE_SONNET_5_5)["speed"]
      .not_nil!.as_s.should eq("standard")
  end

  # The budget lands in `output_config` beside whatever the base builder puts
  # there, which the deep merge is what makes safe. The mapped `effort` that
  # upstream's cell also sees is Phase 10's `map_options`.
  it "writes task_budget into output_config, beside the base's format" do
    schema = JSON.parse(%({"type": "object", "properties": {"answer": {"type": "string"}}}))
    request = extension_request(
      AnthropicOptions.new.task_budget(AnthropicTaskBudget.new(20_000).remaining(5_000)),
    )
    body = Crig::Completion::Options::FinalBody.request_params(
      anthropic_wire(AnthropicClaude::CLAUDE_OPUS_4_8), request,
    ) do |_input|
      # What the wire's own base writes for a request with an output schema.
      format = {"type" => JSON::Any.new("json_schema"), "schema" => schema}
      {"output_config" => JSON::Any.new({"format" => JSON::Any.new(format)})}
    end
    config = body["output_config"].not_nil!.as_h.not_nil!
    config["format"].not_nil!.as_h.not_nil!["type"].as_s.should eq("json_schema")
    budget = config["task_budget"].not_nil!.as_h.not_nil!
    budget["type"].as_s.should eq("tokens")
    budget["total"].as_i.should eq(20_000)
    budget["remaining"].as_i.should eq(5_000)

    # A budget the server counts itself states no `remaining`.
    plain = anthropic_body(AnthropicOptions.new.task_budget(AnthropicTaskBudget.new(64_000)))["output_config"]
    plain.not_nil!.as_h.not_nil!["task_budget"].not_nil!.as_h.not_nil!.has_key?("remaining").should be_false
  end

  it "sends fallbacks in both documented forms" do
    anthropic_body(AnthropicOptions.new.fallbacks(AnthropicFallbacks.default),
      AnthropicClaude::CLAUDE_OPUS_5_5)["fallbacks"].not_nil!.as_s.should eq("default")

    models = AnthropicFallbacks.models([AnthropicClaude::CLAUDE_OPUS_4_8])
    anthropic_body(AnthropicOptions.new.fallbacks(models),
      AnthropicClaude::CLAUDE_OPUS_5_5)["fallbacks"].not_nil!.to_json.should eq(
      [{"model" => AnthropicClaude::CLAUDE_OPUS_4_8}].to_json,
    )
  end

  # The typed container is written whole: an id as the bare string, a skill list
  # as the object. Sending the history's container instead of the typed one is
  # Phase 10's, because the reply's container is not kept as an opaque block yet.
  it "sends the typed container, as an id or a skill list" do
    by_id = anthropic_body(AnthropicOptions.new.container("c-typed"))["container"]
    by_id.not_nil!.as_s.should eq("c-typed")

    skills = AnthropicContainer.skills(
      [
        AnthropicSkill.new(AnthropicSkillKind::Anthropic, "xlsx"),
        AnthropicSkill.new(AnthropicSkillKind::Custom, "skill_abc123").version("latest"),
      ],
    )
    anthropic_body(AnthropicOptions.new.container(skills))["container"].not_nil!.to_json.should eq(
      {
        "skills" => [
          {"type" => "anthropic", "skill_id" => "xlsx"},
          {"type" => "custom", "skill_id" => "skill_abc123", "version" => "latest"},
        ],
      }.to_json,
    )
  end

  it "sends context_management" do
    edits = AnthropicContext.new([JSON.parse(%({"type": "clear_tool_uses_20250919"}))])
    anthropic_body(AnthropicOptions.new.context_management(edits),
      AnthropicClaude::CLAUDE_OPUS_5_5)["context_management"].not_nil!.to_json.should eq(
      {"edits" => [{"type" => "clear_tool_uses_20250919"}]}.to_json,
    )
  end

  it "sends mcp_servers" do
    options = AnthropicOptions.new
      .mcp_server(AnthropicMcpServer.new("https://mcp.example.com/sse", "example"))
      .mcp_server(
        AnthropicMcpServer.new("https://mcp.example.org/sse", "private").authorization_token("t"),
      )
    anthropic_body(options, AnthropicClaude::CLAUDE_OPUS_5_5)["mcp_servers"].not_nil!.to_json.should eq(
      [
        {"type" => "url", "url" => "https://mcp.example.com/sse", "name" => "example"},
        {
          "type"                => "url",
          "url"                 => "https://mcp.example.org/sse",
          "name"                => "private",
          "authorization_token" => "t",
        },
      ].to_json,
    )
  end

  # A null previous id is a conversation's first request, so it is sent; an
  # unset one writes nothing at all.
  it "sends diagnostics_previous_message_id as null or an id" do
    body = anthropic_body(AnthropicOptions.new.diagnostics_previous_message_id(nil),
      AnthropicClaude::CLAUDE_OPUS_5_5)
    body["diagnostics"].not_nil!.to_json.should eq({"previous_message_id" => nil}.to_json)

    body = anthropic_body(AnthropicOptions.new.diagnostics_previous_message_id("msg_1"),
      AnthropicClaude::CLAUDE_OPUS_5_5)
    body["diagnostics"].not_nil!.to_json.should eq({"previous_message_id" => "msg_1"}.to_json)

    anthropic_body(AnthropicOptions.new)["diagnostics"].should be_nil
  end

  # `additional_params` sits above the typed layer, leaf by leaf.
  it "puts raw additional_params above the typed options" do
    options = AnthropicOptions.new.top_k(40).metadata_user_id("typed")
    body = anthropic_body(
      options,
      additional_params: JSON.parse(%({"top_k": 5, "metadata": {"user_id": "raw"}})),
    )
    body["top_k"].not_nil!.as_i.should eq(5)
    body["metadata"].not_nil!.as_h.not_nil!["user_id"].as_s.should eq("raw")
  end

  # Every option set at once writes one section, and no leaf a mapped option, the
  # request or the wire owns.
  it "writes no field a reserved leaf or another section holds" do
    options = AnthropicOptions.new
      .top_k(1)
      .metadata_user_id("u")
      .inference_geo(AnthropicGeo::Us)
      .speed(AnthropicSpeed::Fast)
      .task_budget(AnthropicTaskBudget.new(20_000).remaining(1))
      .fallbacks(AnthropicFallbacks.default)
      .container("c")
      .context_management(AnthropicContext.new([JSON.parse(%({"type": "x"}))]))
      .mcp_server(AnthropicMcpServer.new("u", "n"))
      .diagnostics_previous_message_id(nil)

    sections = options.sections
    sections.keys.should eq([Crig::Completion::Options::ProviderOptions::SHARED])
    shared = sections[Crig::Completion::Options::ProviderOptions::SHARED].as_h.not_nil!
    # Every field is set, and no more.
    shared.size.should eq(10)

    reserved = %w[
      /model /messages /max_tokens /system /temperature /top_p /stop_sequences /stream
      /tools /tool_choice /cache_control /service_tier /thinking /output_config/effort
      /output_config/format
    ]
    written = Set(String).new
    reserve_anthropic_leaves(JSON::Any.new(shared), "", written)
    written.each do |leaf|
      reserved.each do |owned|
        next unless leaf == owned || leaf.starts_with?("#{owned}/") || owned.starts_with?("#{leaf}/")

        fail "#{leaf} writes the reserved #{owned}"
      end
    end

    # The same against what this wire itself encodes, so a leaf the walk above
    # cannot name (one no request in this cell sets) is still compared.
    extension_assert_no_reserved_leaf(
      [anthropic_wire(AnthropicClaude::CLAUDE_HAIKU_4_5), anthropic_wire(AnthropicClaude::CLAUDE_OPUS_5_5)],
      options,
    )
  end

  # A gateway speaking the Messages format reads its own entry, never Anthropic's.
  it "is not read by a Messages-format dialect" do
    options = AnthropicOptions.new.top_k(40).metadata_user_id("u-1")
    {
      AnthropicClaude::Wire::Dialects::ZAI     => "glm-4.6",
      AnthropicClaude::Wire::Dialects::MINIMAX => "MiniMax-M2.7",
    }.each do |dialect, model|
      gateway = AnthropicClaude::AnthropicConfig.with_key(dialect, "sk-test").completion(model)
      gateway.describe.name.should_not eq(AnthropicExtension::PROVIDER)
      extension_body(gateway, options).empty?.should be_true

      # And the wire's own encode is the same with the entry as without it.
      plain = extension_encoded_body(gateway, extension_request(AnthropicOptions.new), Crig::Wire::Mode::Unary)
      typed = extension_encoded_body(gateway, extension_request(options), Crig::Wire::Mode::Unary)
      typed.should eq(plain)
    end
  end

  # Built here, not recorded: no unary recording holds `speed`, a refusal's
  # `stop_details` or a `fallback` block.
  it "reads speed, stop details and a leading fallback from a reply" do
    refusal = anthropic_reply(
      %([{"type": "fallback", "from": {"model": "#{AnthropicClaude::CLAUDE_OPUS_5_5}"},
          "to": {"model": "#{AnthropicClaude::CLAUDE_OPUS_4_8}"}},
         {"type": "text", "text": "ok"}]),
      %({"input_tokens": 1, "output_tokens": 1, "speed": "fast"}),
      %({"stop_details": {"type": "refusal", "category": "cyber", "explanation": "no"}}),
    )
    extras = AnthropicExtras.from_reply(ANTHROPIC_MESSAGES_API, refusal)
    extras.speed.should eq("fast")
    extras.fallback_model.should eq(AnthropicClaude::CLAUDE_OPUS_4_8)
    extras.stop_reason.should eq("end_turn")
    details = extras.stop_details.not_nil!
    details.kind.should eq("refusal")
    details.category.should eq("cyber")
    details.explanation.should eq("no")

    # Only a leading block switches: a later one is the turn's content.
    late = anthropic_reply(
      %([{"type": "text", "text": "ok"},
         {"type": "fallback", "from": {"model": "#{AnthropicClaude::CLAUDE_OPUS_5_5}"},
          "to": {"model": "#{AnthropicClaude::CLAUDE_OPUS_4_8}"}}]),
      %({"input_tokens": 1, "output_tokens": 1}),
    )
    late_extras = AnthropicExtras.from_reply(ANTHROPIC_MESSAGES_API, late)
    late_extras.fallback_model.should be_nil
    late_extras.speed.should be_nil
  end

  # The usage fields the extras read are the ones the reply's usage document holds,
  # and a sparse one reads as absent or zero rather than as an error.
  it "reads cache_creation, server_tool_use and the container from a reply" do
    raw = anthropic_reply(
      %([{"type": "text", "text": "ok"}]),
      %({"input_tokens": 1, "output_tokens": 1,
         "cache_creation": {"ephemeral_5m_input_tokens": 7, "ephemeral_1h_input_tokens": 3},
         "server_tool_use": {"web_search_requests": 2, "web_fetch_requests": 1},
         "service_tier": "standard", "inference_geo": "us"}),
      %({"container": {"id": "c-reply", "expires_at": "2026-10-03T00:00:00Z"}}),
    )
    extras = AnthropicExtras.from_reply(ANTHROPIC_MESSAGES_API, raw)
    created = extras.cache_creation.not_nil!
    created.ephemeral_5m_input_tokens.should eq(7)
    created.ephemeral_1h_input_tokens.should eq(3)
    use = extras.server_tool_use.not_nil!
    use.web_search_requests.should eq(2)
    use.web_fetch_requests.should eq(1)
    extras.service_tier.should eq("standard")
    extras.inference_geo.should eq("us")
    container = extras.container.not_nil!
    container.id.should eq("c-reply")
    container.expires_at.should eq("2026-10-03T00:00:00Z")

    # A sparse reply and a partial cache-write document: an absent field is nil,
    # and a missing count is zero, as upstream's defaults make it.
    sparse = AnthropicExtras.from_reply(
      ANTHROPIC_MESSAGES_API,
      anthropic_reply(
        %([{"type": "text", "text": "ok"}]),
        %({"input_tokens": 1, "output_tokens": 1, "cache_creation": {"ephemeral_5m_input_tokens": 4}}),
      ),
    )
    sparse.container.should be_nil
    sparse.server_tool_use.should be_nil
    partial = sparse.cache_creation.not_nil!
    partial.ephemeral_5m_input_tokens.should eq(4)
    partial.ephemeral_1h_input_tokens.should eq(0)

    # A field of the wrong shape is an error, as upstream's `Deserialize` makes it.
    expect_raises(JSON::ParseException) do
      AnthropicExtras.from_reply(ANTHROPIC_MESSAGES_API, JSON.parse(%({"usage": {"speed": 3}})))
    end
  end
end

# The JSON pointer of every leaf under `value`: a scalar, an array or an empty
# object.
private def reserve_anthropic_leaves(value : JSON::Any, at : String, leaves : Set(String)) : Nil
  fields = value.as_h?
  if fields && !fields.empty?
    fields.each { |key, field| reserve_anthropic_leaves(field, "#{at}/#{key}", leaves) }
  else
    leaves << at
  end
end
