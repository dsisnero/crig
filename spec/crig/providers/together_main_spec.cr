require "../../spec_helper"

describe Crig::Providers::Together do
  it "supports direct and builder client initialization" do
    client = Crig::Providers::Together::Client.new("dummy-key")
    builder_client = Crig::Providers::Together::Client.builder.api_key("dummy-key").build

    client.api_key.token.should eq("dummy-key")
    builder_client.api_key.token.should eq("dummy-key")
  end

  it "rejects a request when reasoning-only history is filtered out" do
    assistant = Crig::Completion::Message.new(
      Crig::Completion::Message::Role::Assistant,
      Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.reasoning("hidden").as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)
      ),
    )
    request = Crig::Completion::Request::CompletionRequest.new(
      Crig::OneOrMany(Crig::Completion::Message).one(assistant),
    )

    expect_raises(Crig::Completion::CompletionError, /no provider-compatible messages/) do
      Crig::Providers::Together::TogetherAICompletionRequest
        .from_request(Crig::Providers::Together::LLAMA_3_70B_INSTRUCT_TURBO, request)
    end
  end

  it "serializes a required tool choice in the OpenAI-compatible dialect" do
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello")
      .tool_choice(Crig::Completion::ToolChoice.required)
      .build

    payload = Crig::Providers::Together::TogetherAICompletionRequest
      .from_request(Crig::Providers::Together::LLAMA_3_70B_INSTRUCT_TURBO, request)
      .to_json_value

    payload["tool_choice"].as_s.should eq("required")
  end

  it "forwards max_tokens through the OpenAI-compatible request" do
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello")
      .max_tokens(123_i64)
      .build

    payload = Crig::Providers::Together::TogetherAICompletionRequest
      .from_request(Crig::Providers::Together::LLAMA_3_70B_INSTRUCT_TURBO, request)
      .to_json_value

    payload["max_tokens"].as_i.should eq(123)
  end

  it "rejects a non-array additional_params tools payload before sending" do
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello")
      .additional_params(JSON.parse(%({"tools":{"type":"function"}})))
      .build

    expect_raises(Crig::Completion::CompletionError, /additional_params\.tools/) do
      Crig::Providers::Together::TogetherAICompletionRequest
        .from_request(Crig::Providers::Together::LLAMA_3_70B_INSTRUCT_TURBO, request)
    end
  end

  it "merges raw function tools while preserving native tools for provider hooks" do
    typed_tool = Crig::Completion::ToolDefinition.new("lookup", "Look up a value", JSON.parse(%({"type":"object"})))
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello")
      .tool(typed_tool)
      .additional_params(JSON.parse(%({"tools":[{
        "type":"function",
        "function":{"name":"search","description":"Search","parameters":{"type":"object"}}
      },{"type":"browser_search"}]})))
      .build

    converted = Crig::Providers::Together::TogetherAICompletionRequest
      .from_request(Crig::Providers::Together::LLAMA_3_70B_INSTRUCT_TURBO, request)

    converted.tools.map(&.function.name).should eq(["lookup", "search"])
    converted.additional_params.not_nil!["tools"].as_a.map(&.["type"].as_s).should eq(["browser_search"])
  end

  it "serializes a forced specific tool as one OpenAI function object" do
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello")
      .tool_choice(Crig::Completion::ToolChoice.specific(["lookup"]))
      .build

    payload = Crig::Providers::Together::TogetherAICompletionRequest
      .from_request(Crig::Providers::Together::LLAMA_3_70B_INSTRUCT_TURBO, request)
      .to_json_value

    payload["tool_choice"]["type"].as_s.should eq("function")
    payload["tool_choice"]["function"]["name"].as_s.should eq("lookup")
  end

  it "rejects forcing more than one specific tool" do
    request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hello")
      .tool_choice(Crig::Completion::ToolChoice.specific(["lookup", "search"]))
      .build

    expect_raises(Crig::Completion::CompletionError, /exactly one specific tool/) do
      Crig::Providers::Together::TogetherAICompletionRequest
        .from_request(Crig::Providers::Together::LLAMA_3_70B_INSTRUCT_TURBO, request)
    end
  end
end
