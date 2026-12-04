require "../../../../spec_helper"

# The Chat Completions wire's dialect rewrites (ported from
# `providers/openai/completion/tests.rs`'s
# `additional_params_function_tools_merge_and_native_tools_stay` and
# `providers/openai/wire/chat/tests.rs`'s
# `groq_replays_reasoning_turns_without_reasoning_content`, upstream #2538,
# #1890): a request's `additional_params.tools` splits by shape — function
# tools join the typed tool array, bare native tools stay behind for the
# dialect's own rewrite — and a dialect that rejects `reasoning_content`
# replays a reasoning turn without it.
private def body_rewrite_wire(
  provider : String,
  quirks : Crig::Providers::OpenAI::Wire::Chat::Quirks,
  model : String = "m",
) : Crig::Providers::OpenAI::Wire::Chat::ChatWire
  chat_wire_config(provider: provider, quirks: quirks).chat(model)
end

private def body_rewrite_body(encoded : Crig::Wire::Encoded) : JSON::Any
  bytes = encoded.body.bytes || raise "a chat request body is bytes"
  JSON.parse(String.new(bytes))
end

private def body_rewrite_history : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [
      Crig::Completion::Message.user("think first"),
      Crig::Completion::Message.new(
        Crig::Completion::Message::Role::Assistant,
        [
          Crig::Completion::AssistantContent.reasoning("private chain")
            .as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
          Crig::Completion::AssistantContent.text("visible answer")
            .as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
        ],
      ),
      Crig::Completion::Message.user("and then?"),
    ],
  )
end

# Retained v0.43 custom entrypoint; configured v0.44 Groq inherits None.
private def body_rewrite_legacy_groq
  Crig::Providers::OpenAI::Wire::Chat::Quirks.new(
    rewrite: Crig::Providers::OpenAI::Wire::Chat::BodyRewrite::GroqCompoundTools,
  )
end

private def body_rewrite_tool(name : String, description : String) : Crig::Completion::ToolDefinition
  Crig::Completion::ToolDefinition.new(
    name,
    description,
    JSON.parse(%({"type":"object","properties":{}})),
  )
end

describe "OpenAI Chat wire dialect rewrites (v0.43)" do
  it "merges additional_params function tools and leaves native tools behind" do
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("Hello")],
      tools: [body_rewrite_tool("builder_tool", "from the builder")],
      additional_params: JSON.parse(
        %({"tools":[) +
        %({"type":"function","function":{"name":"params_tool","description":"from additional_params",) +
        %("parameters":{"type":"object","properties":{}}}},) +
        %({"type":"browser_search"}]})
      ),
    )

    body = openai_chat_body("gpt-4o-mini", request)

    # Both function tools take the wire's function shape; a native tool stays
    # exactly as the caller passed it.
    body["tools"].as_a.map { |tool| tool["type"].as_s }.should eq(["function", "function", "browser_search"])
    body["tools"].as_a[0]["function"]["name"].as_s.should eq("builder_tool")
    body["tools"].as_a[1]["function"]["name"].as_s.should eq("params_tool")
  end

  it "replays a reasoning turn without reasoning_content where the dialect rejects it" do
    groq = body_rewrite_body(
      body_rewrite_wire("groq", body_rewrite_legacy_groq)
        .encode(body_rewrite_history, Crig::Wire::Mode::Unary)
    )
    assistant = groq["messages"].as_a[1]
    assistant["role"].as_s.should eq("assistant")
    assistant["content"].to_s.should contain("visible answer")
    assistant.as_h.has_key?("reasoning_content").should be_false

    # DeepSeek keeps echoing it: its thinking tool loops require the field.
    deepseek = body_rewrite_body(
      body_rewrite_wire("deepseek", Crig::Providers::OpenAI::Wire::Chat::Quirks.deepseek)
        .encode(body_rewrite_history, Crig::Wire::Mode::Unary)
    )
    deepseek["messages"].as_a[1]["reasoning_content"].as_s.should eq("private chain")
  end

  it "folds a Groq dialect's native tools into compound_custom" do
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("search")],
      tools: [body_rewrite_tool("lookup", "a function tool")],
      additional_params: JSON.parse(
        %({"tools":[{"type":"browser_search"},{"type":"code_interpreter"},{"type":"browser_search"}]})
      ),
    )

    body = body_rewrite_body(
      body_rewrite_wire("groq", body_rewrite_legacy_groq)
        .encode(request, Crig::Wire::Mode::Unary)
    )

    # The legacy `GroqCompoundTools` rewrite tag no longer folds passthrough
    # tools; the raw array travels as the caller wrote it (Phase 11 retires the
    # tag).
    types = body["tools"].as_a.map { |tool| tool["type"].as_s }
    types.should eq(["function", "browser_search", "code_interpreter", "browser_search"])
    body["tools"].as_a.first["function"]["name"].as_s.should eq("lookup")
  end

  it "rejects an additional_params.tools payload that is not an array" do
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("search")],
      additional_params: JSON.parse(%({"tools":"browser_search"})),
    )

    error = expect_raises(Crig::EncodeError) do
      body_rewrite_wire("groq", body_rewrite_legacy_groq)
        .encode(request, Crig::Wire::Mode::Unary)
    end
    error.message.to_s.should contain("Invalid OpenAI Chat Completions `additional_params.tools` payload")
  end

  it "passes a caller's raw function tool through unchanged" do
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("Hello")],
      additional_params: JSON.parse(%({"tools":[{"type":"function","function":{"name":"raw"}}]})),
    )

    body = openai_chat_body("gpt-4o-mini", request)
    body["tools"].as_a.first["function"]["name"].as_s.should eq("raw")
  end
end
