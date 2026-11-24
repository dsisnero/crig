require "../../../spec_helper"

# A static-prefix cache TTL (upstream `with_static_prefix_cache_ttl`,
# `providers/anthropic/completion/tests.rs`): the breakpoints on the prefix —
# the last tool and the system block — can live longer than the conversation
# tail, and asking for one marks the prefix even without manual prompt caching.
# v0.44 §12.1 deleted the automatic-caching knobs, so a top-level breakpoint is a
# raw `cache_control` in `additional_params` — the highest-ranked layer.
private def static_prefix_request(top_level_cache_control : String? = nil) : Crig::Completion::Request::CompletionRequest
  builder = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Hello")
    .preamble("System prompt")
    .max_tokens(64_i64)
    .tool(
      Crig::Completion::ToolDefinition.new(
        "cached_tool",
        "A cached tool",
        JSON.parse(%({"type":"object","properties":{}})),
      ),
    )
  if raw = top_level_cache_control
    builder = builder.additional_params(JSON.parse(%({"cache_control":#{raw}})))
  end
  builder.build
end

private def static_prefix_payload(
  prompt_caching : Bool = false,
  top_level_cache_control : String? = nil,
  static_prefix_cache_ttl : Crig::Providers::Anthropic::CacheTtl? = nil,
) : JSON::Any
  Crig::Providers::Anthropic::AnthropicCompletionRequest.from_params(
    Crig::Providers::Anthropic::AnthropicRequestParams.new(
      Crig::Providers::Anthropic::CLAUDE_SONNET_4_6,
      static_prefix_request(top_level_cache_control),
      prompt_caching: prompt_caching,
      static_prefix_cache_ttl: static_prefix_cache_ttl,
    ),
  ).to_json_value
end

# The `cache_control` of the last content block of the last message, when it
# has one.
private def static_prefix_tail(payload : JSON::Any) : JSON::Any?
  last = payload["messages"].as_a.last
  content = last["content"]
  return last["cache_control"]? unless content.as_a?

  content.as_a.last["cache_control"]?
end

describe "Anthropic static prefix cache TTL" do
  it "splits the prefix and the tail under manual caching" do
    payload = static_prefix_payload(
      prompt_caching: true,
      static_prefix_cache_ttl: Crig::Providers::Anthropic::CacheTtl::OneHour,
    )

    payload["tools"].as_a.first["cache_control"]["ttl"].as_s.should eq("1h")
    payload["system"].as_a.last["cache_control"]["ttl"].as_s.should eq("1h")
    # The tail keeps the five-minute default: a marker with no ttl field.
    tail = static_prefix_tail(payload)
    tail.not_nil!["type"].as_s.should eq("ephemeral")
    tail.not_nil!["ttl"]?.should be_nil
    payload["cache_control"]?.should be_nil
  end

  it "marks the prefix and leaves the tail to the provider's own breakpoint" do
    payload = static_prefix_payload(
      top_level_cache_control: %({"type":"ephemeral"}),
      static_prefix_cache_ttl: Crig::Providers::Anthropic::CacheTtl::OneHour,
    )

    payload["tools"].as_a.first["cache_control"]["ttl"].as_s.should eq("1h")
    payload["system"].as_a.last["cache_control"]["ttl"].as_s.should eq("1h")
    # The moving tail breakpoint is the provider's own, at the default TTL.
    payload["cache_control"]["type"].as_s.should eq("ephemeral")
    payload["cache_control"]["ttl"]?.should be_nil
    static_prefix_tail(payload).should be_nil
  end

  it "marks the prefix alone, with no tail and no top-level breakpoint" do
    payload = static_prefix_payload(
      static_prefix_cache_ttl: Crig::Providers::Anthropic::CacheTtl::OneHour,
    )

    payload["tools"].as_a.first["cache_control"]["ttl"].as_s.should eq("1h")
    payload["system"].as_a.last["cache_control"]["ttl"].as_s.should eq("1h")
    payload["cache_control"]?.should be_nil
    static_prefix_tail(payload).should be_nil
  end

  it "refuses a five-minute prefix under a one-hour top-level breakpoint" do
    error = expect_raises(Crig::EncodeError) do
      static_prefix_payload(
        top_level_cache_control: %({"type":"ephemeral","ttl":"1h"}),
        static_prefix_cache_ttl: Crig::Providers::Anthropic::CacheTtl::FiveMinutes,
      )
    end

    message = error.message.not_nil!
    message.should contain("with_static_prefix_cache_ttl")
    message.should contain("raw top-level")
  end

  it "accepts a five-minute prefix that matches the automatic default" do
    # 5m prefix and a 5m top-level breakpoint are uniform, not an inversion.
    payload = static_prefix_payload(
      top_level_cache_control: %({"type":"ephemeral"}),
      static_prefix_cache_ttl: Crig::Providers::Anthropic::CacheTtl::FiveMinutes,
    )

    payload["tools"].as_a.first["cache_control"]["type"].as_s.should eq("ephemeral")
    # An explicit knob states its TTL, equivalent to the omitted default.
    payload["tools"].as_a.first["cache_control"]["ttl"].as_s.should eq("5m")
  end

  it "spends the same marker budget manual caching does" do
    # Automatic mode reserves one marker for the provider's own breakpoint; the
    # static prefix spends from what is left — the final tool and the system.
    payload = static_prefix_payload(
      top_level_cache_control: %({"type":"ephemeral"}),
      static_prefix_cache_ttl: Crig::Providers::Anthropic::CacheTtl::OneHour,
    )

    markers = payload["tools"].as_a.count { |tool| !tool["cache_control"]?.try(&.raw).nil? }
    markers += payload["system"].as_a.count { |block| !block["cache_control"]?.try(&.raw).nil? }
    markers += 1 unless payload["cache_control"]?.try(&.raw).nil?

    markers.should eq(3)
  end
end
