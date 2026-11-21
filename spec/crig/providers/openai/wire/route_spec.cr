require "../../../../spec_helper"

# The route-dispatching completion wire's options, reached the way a caller
# reaches them (ported from `providers/openai/wire/route/tests.rs`, upstream
# #2538, #2636).
#
# `OpenAIConfig#completion` yields an `OpenAiWire`, so every per-route option
# has to be reachable on that wire or it is not reachable at all. Each cell
# asserts on the *encoded request*: an option that only sets a field the
# encoder ignores is not forwarded.
private alias RouteWire = Crig::Providers::OpenAI::Wire::OpenAiWire
private alias RouteConfig = Crig::Providers::OpenAI::OpenAIConfig
private alias RouteKind = Crig::Providers::OpenAI::Wire::Route
private alias RouteDialects = Crig::Providers::OpenAI::Wire::Dialects
private alias RouteHooks = Crig::Providers::OpenAI::Wire::DialectHooks
private alias RouteQuirks = Crig::Providers::OpenAI::Wire::Quirks
private alias RouteDialect = Crig::Providers::OpenAI::Wire::Dialect
private alias RoutePlacement = Crig::Providers::OpenAI::SystemInstructionsPlacement
private alias RouteTool = Crig::Providers::OpenAI::ResponsesToolDefinition
private alias RouteRequest = Crig::Completion::Request::CompletionRequest

# Completion envelopes the synthetic hooks counted.
ROUTE_ENVELOPE_CALLS = Atomic(Int32).new(0)

# A turn with a system prompt, a tool and a tool result, so each option under
# test has something in the body it could change.
private def route_request : RouteRequest
  call = Crig::Completion::AssistantContent.tool_call("call_1", "lookup", JSON.parse(%({"q":"x"})))
  result = Crig::Completion::UserContent.tool_result_with_call_id("call_1", "call_1", "the answer")
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [
      Crig::Completion::Message.system("be brief"),
      Crig::Completion::Message.user("probe"),
      Crig::Completion::Message.new(
        Crig::Completion::Message::Role::Assistant,
        Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(call),
      ),
      Crig::Completion::Message.new(
        Crig::Completion::Message::Role::User,
        Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(result),
      ),
    ],
    tools: [
      Crig::Completion::ToolDefinition.new(
        "lookup",
        "look something up",
        JSON.parse(%({"type":"object","properties":{"q":{"type":"string"}}})),
      ),
    ],
  )
end

# The body `wire` sends for the shared turn.
private def route_body(wire : RouteWire, request : RouteRequest = route_request) : JSON::Any
  encoded = wire.encode(request, Crig::Wire::Mode::Unary)
  JSON.parse(String.new(encoded.body.bytes || raise "a completion body is bytes"))
end

# How many `Authorization` headers a request carries. A hook that replaces the
# credential header must not leave the original behind.
private def route_authorizations(request : HTTP::Request) : Int32
  count = 0
  request.headers.each { |name, _| count += 1 if name.downcase == "authorization" }
  count
end

# What `provider`'s route sends after `option` rewrote its wire.
private def route_body(provider : RouteConfig, option : RouteWire -> RouteWire) : JSON::Any
  route_body(option.call(provider.completion("gpt-5.2")))
end

# `option` changes what `changes` sends and leaves `unchanged` as it was — a
# route without the option is a no-op, not a panic and not a type error.
private def route_only_on(
  changes : RouteConfig,
  unchanged : RouteConfig,
  option : RouteWire -> RouteWire,
) : Nil
  changed = changes.completion("gpt-5.2")
  route_body(option.call(changed)).should_not eq(route_body(changed))
  untouched = unchanged.completion("gpt-5.2")
  route_body(option.call(untouched)).should eq(route_body(untouched))
end

private def route_chat : RouteConfig
  RouteConfig.new("sk-test").with_route(RouteKind::Chat)
end

private def route_responses : RouteConfig
  RouteConfig.new("sk-test").with_route(RouteKind::Responses)
end

private def route_hosted_tool : RouteTool
  RouteTool.function("hosted", "a provider-side tool", JSON.parse(%({"type":"object"})))
end

# The placement `with_system_instructions_as_messages` is sugar for.
private def route_as_messages(wire : RouteWire) : RouteWire
  wire.with_system_instructions_placement(RoutePlacement::InputSystemMessages)
end

# A synthetic dialect with hooks, so extension dispatch and precedence are
# exercised without provider identity.
private def route_hooked_dialect : RouteDialect
  hooks = RouteHooks.new(
    default_endpoint: ->(key : String) { key == "regional" ? "https://region.invalid" : nil },
    model_route: ->(model : String) { model == "responses-model" ? RouteKind::Responses : RouteKind::Chat },
    completion_envelope: ->(provider : RouteConfig, request : RouteRequest, headers : HTTP::Headers) do
      ROUTE_ENVELOPE_CALLS.add(1)
      provider.api_key.expose.should eq("regional")
      request.chat_history.empty?.should be_false
      headers["Authorization"]?.should eq("Bearer regional")
      headers.delete("Authorization")
      headers["Authorization"] = "custom credential"
      headers["x-custom-envelope"] = "applied"
    end,
    modality_envelope: nil,
  )
  RouteDialect.gateway("custom", "https://default.invalid", "UNUSED_KEY").with_quirks(
    RouteQuirks.new(hooks: hooks)
  )
end

describe Crig::Providers::OpenAI::Wire::OpenAiWire do
  it "reaches strict tools on both routes" do
    [route_chat, route_responses].each do |provider|
      wire = provider.completion("gpt-5.2")
      route_body(wire.with_strict_tools).should_not eq(route_body(wire))
    end
  end

  it "reaches tool-result array content on the chat route only" do
    route_only_on(route_chat, route_responses, ->(wire : RouteWire) { wire.with_tool_result_array_content })
  end

  it "reaches prompt caching on the chat route only" do
    route_only_on(
      RouteConfig.with_key(RouteDialects::OPENROUTER, "sk-test").with_route(RouteKind::Chat),
      RouteConfig.with_key(RouteDialects::OPENROUTER, "sk-test").with_route(RouteKind::Responses),
      ->(wire : RouteWire) { wire.with_prompt_caching },
    )
  end

  it "changes both encoded OpenAI routes when the system prefix changes" do
    changed = route_request
    original = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        Crig::Completion::Message.system("different task rules"),
      ] + changed.chat_history[1..],
      tools: changed.tools,
    )
    [route_chat, route_responses].each do |provider|
      route_body(provider.completion("gpt-5.2"), original)
        .should_not eq(route_body(provider.completion("gpt-5.2"), changed))
    end
  end

  it "reaches a wire-level tool on the responses route only" do
    route_only_on(route_responses, route_chat, ->(wire : RouteWire) { wire.with_tool(route_hosted_tool) })
  end

  it "reaches wire-level tools on the responses route only" do
    route_only_on(
      route_responses,
      route_chat,
      ->(wire : RouteWire) { wire.with_tools([route_hosted_tool]) },
    )
  end

  it "reaches the system instruction placement on the responses route only" do
    route_only_on(route_responses, route_chat, ->(wire : RouteWire) { route_as_messages(wire) })
  end

  it "reaches system instructions as messages on the responses route only" do
    route_only_on(
      route_responses,
      route_chat,
      ->(wire : RouteWire) { wire.with_system_instructions_as_messages },
    )
    # The sugar is the placement, which is what the encoded body shows.
    route_body(route_responses, ->(wire : RouteWire) { wire.with_system_instructions_as_messages })
      .should eq(route_body(route_responses, ->(wire : RouteWire) { route_as_messages(wire) }))
  end

  it "applies dialect hooks to both routes without provider identity" do
    ROUTE_ENVELOPE_CALLS.set(0)
    dialect = route_hooked_dialect
    RouteConfig.with_key(dialect, "other").base_url.should eq("https://default.invalid")
    provider = RouteConfig.with_key(dialect, "regional")
    provider.base_url.should eq("https://region.invalid")
    provider.completion("responses-model").route.should eq(RouteKind::Responses)
    provider.completion("chat-model").route.should eq(RouteKind::Chat)

    calls = 0
    ["responses-model", "chat-model"].each do |model|
      [RouteKind::Chat, RouteKind::Responses].each do |route|
        overridden = provider.with_route(route).with_base_url("https://explicit.invalid")
        direct = case route
                 in .chat?      then RouteWire.of(overridden.chat(model))
                 in .responses? then RouteWire.of(overridden.responses(model))
                 end
        [overridden.completion(model), direct].each do |wire|
          [Crig::Wire::Mode::Unary, Crig::Wire::Mode::Streaming].each do |mode|
            encoded = wire.encode(route_request, mode)
            calls += 1
            ROUTE_ENVELOPE_CALLS.get.should eq(calls)
            # Crystal's request carries the target; the host lives with the
            # transport, so the wire's configuration is where it is read.
            wire.provider.base_url.should eq("https://explicit.invalid")
            encoded.request.headers["x-custom-envelope"]?.should eq("applied")
            encoded.request.headers["Authorization"]?.should eq("custom credential")
            route_authorizations(encoded.request).should eq(1)
            expectation = case route
                          in .chat?      then "/chat/completions"
                          in .responses? then "/responses"
                          end
            URI.parse(encoded.request.resource).path.should eq(expectation)
          end
        end
      end
    end

    # A registered name cannot hide changed hooks: the value is not the
    # registered constant, so it cannot be persisted by name.
    expect_raises(Crig::Providers::OpenAI::Wire::DialectError) { provider.to_json }
  end

  it "returns completion envelope builder errors on both routes" do
    hooks = RouteHooks.new(
      completion_envelope: ->(_provider : RouteConfig, _request : RouteRequest, headers : HTTP::Headers) { headers["invalid\nname"] = "value" },
    )
    dialect = RouteDialect.gateway("custom-invalid", "https://invalid.invalid", "UNUSED_KEY").with_quirks(
      RouteQuirks.new(hooks: hooks)
    )
    provider = RouteConfig.with_key(dialect, "test")
    [RouteWire.of(provider.chat("model")), RouteWire.of(provider.responses("model"))].each do |wire|
      expect_raises(Crig::EncodeError) { wire.encode(route_request, Crig::Wire::Mode::Unary) }
    end
    # A registered name cannot hide changed hooks.
    expect_raises(Crig::Providers::OpenAI::Wire::DialectError) { provider.to_json }
  end

  it "stamps a modality request with the dialect's modality envelope" do
    hooks = RouteHooks.new(
      modality_envelope: ->(provider : RouteConfig, request : HTTP::Request) do
        request.headers["Authorization"] = "Bearer modality-#{provider.api_key.expose}"
        request.headers["x-modality-envelope"] = "applied"
      end,
    )
    dialect = RouteDialect.gateway("custom-modality", "https://modality.invalid", "UNUSED_KEY").with_quirks(
      RouteQuirks.new(hooks: hooks)
    )
    encoded = RouteConfig.with_key(dialect, "token")
      .embedding("text-embedding-3-small")
      .encode(["probe"], Crig::Wire::Mode::Unary)
    encoded.request.headers["Authorization"]?.should eq("Bearer modality-token")
    encoded.request.headers["x-modality-envelope"]?.should eq("applied")
    route_authorizations(encoded.request).should eq(1)
  end

  it "selects the route from the configuration, the hook and the dialect default" do
    # A configuration's own route wins over the hook.
    hooked = RouteConfig.with_key(route_hooked_dialect, "regional")
    hooked.with_route(RouteKind::Responses).completion("chat-model").route.should eq(RouteKind::Responses)
    hooked.with_route(RouteKind::Chat).completion("responses-model").route.should eq(RouteKind::Chat)
    # Without one, the hook refines the default, and a dialect without hooks
    # answers on its static route.
    hooked.completion("responses-model").route.should eq(RouteKind::Responses)
    hooked.completion("chat-model").route.should eq(RouteKind::Chat)
    RouteConfig.new("sk-test").completion("gpt-5.2").route.should eq(RouteKind::Responses)
    RouteConfig.with_key(RouteDialects::GROQ, "gsk-test").completion("llama").route.should eq(RouteKind::Chat)
  end

  it "round-trips the route-dispatching wire through storage" do
    [route_chat, route_responses].each do |provider|
      wire = provider.completion("gpt-5.2")
      restored = RouteWire.from_json(wire.to_json)
      restored.route.should eq(wire.route)
      restored.describe.name.should eq(wire.describe.name)
      restored.describe.model.should eq(wire.describe.model)
      route_body(restored).should eq(route_body(wire))
    end
  end
end
