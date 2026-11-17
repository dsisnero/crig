require "../../../spec_helper"

module Crig::Providers::OpenAI
  # Mirrors upstream `weather_tool_definition()` in responses_api/tests.rs.
  WEATHER_TOOL_PARAMS = JSON.parse(%({
    "type":"object",
    "properties":{
      "location":{"type":"string"},
      "unit":{"type":"string","enum":["celsius","fahrenheit"]}
    },
    "required":["location"]
  }))
end

describe Crig::Providers::OpenAI::ResponsesToolDefinition do
  describe "strict mode (upstream #2477 via #2530)" do
    it "function tools are non-strict by default and keep their schema untouched" do
      tool = Crig::Providers::OpenAI::ResponsesToolDefinition.function(
        "get_weather",
        "Get the weather",
        Crig::Providers::OpenAI::WEATHER_TOOL_PARAMS,
      )

      tool.strict?.should be_false
      tool.parameters["required"].to_json.should eq(%(["location"]))
      tool.parameters["additionalProperties"]?.should be_nil

      # Omitted `strict` means "try strict" on the Responses API; `false` must be explicit.
      serialized = tool.to_json_value
      serialized["strict"].should eq(JSON::Any.new(false))
    end

    it "strict_function tools sanitize the schema and force every property into required" do
      tool = Crig::Providers::OpenAI::ResponsesToolDefinition.strict_function(
        "get_weather",
        "Get the weather",
        Crig::Providers::OpenAI::WEATHER_TOOL_PARAMS,
      )

      tool.strict?.should be_true
      tool.parameters["additionalProperties"].should eq(JSON::Any.new(false))
      tool.parameters["required"].to_json.should eq(%(["location","unit"]))
    end

    it "function serialization always carries an explicit strict flag" do
      non_strict = Crig::Providers::OpenAI::ResponsesToolDefinition.function(
        "get_weather",
        "Get the weather",
        Crig::Providers::OpenAI::WEATHER_TOOL_PARAMS,
      )
      non_strict.to_json_value["strict"].should eq(JSON::Any.new(false))

      strict = Crig::Providers::OpenAI::ResponsesToolDefinition.strict_function(
        "get_weather",
        "Get the weather",
        Crig::Providers::OpenAI::WEATHER_TOOL_PARAMS,
      )
      strict.to_json_value["strict"].should eq(JSON::Any.new(true))
    end

    it "with_strict only affects function tools" do
      strict_tool = Crig::Providers::OpenAI::ResponsesToolDefinition.function(
        "get_weather",
        "Get the weather",
        Crig::Providers::OpenAI::WEATHER_TOOL_PARAMS,
      ).with_strict

      strict_tool.strict?.should be_true
      strict_tool.parameters["additionalProperties"].should eq(JSON::Any.new(false))

      hosted = Crig::Providers::OpenAI::ResponsesToolDefinition.web_search.with_strict
      hosted.strict?.should be_false
      hosted.parameters.raw.should be_nil
    end

    it "hosted tools never serialize a strict flag or parameters" do
      serialized = Crig::Providers::OpenAI::ResponsesToolDefinition.web_search.to_json_value

      serialized["strict"]?.should be_nil
      serialized["parameters"]?.should be_nil
      serialized["type"].as_s.should eq("web_search")
    end

    it "converts core tool definitions non-strict by default" do
      tool = Crig::Completion::ToolDefinition.new(
        "lookup_weather",
        "Look up weather by city",
        JSON.parse(%({"type":"object","properties":{"city":{"type":"string"}}})),
      )

      response_tool = Crig::Providers::OpenAI::ResponsesToolDefinition.from_tool_definition(tool)

      response_tool.kind.should eq("function")
      response_tool.strict?.should be_false
      response_tool.to_json_value["strict"].should eq(JSON::Any.new(false))
      response_tool.to_json_value["parameters"]["additionalProperties"]?.should be_nil
    end
  end
end

describe Crig::Providers::OpenAI::ResponsesCompletionModel do
  describe "strict tools (upstream #2477 via #2530)" do
    it "keeps request tools non-strict by default" do
      model = Crig::Providers::OpenAI::ResponsesCompletionModel.new(Crig::Providers::OpenAI::Client.new("test-key"), "gpt")
      request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Hi")
        .tool(Crig::Completion::ToolDefinition.new(
          "get_weather",
          "Get the weather",
          Crig::Providers::OpenAI::WEATHER_TOOL_PARAMS,
        ))
        .build

      payload = model.create_completion_request(request).to_json_value
      tool = payload["tools"].as_a.first

      tool["strict"].should eq(JSON::Any.new(false))
      tool["parameters"]["additionalProperties"]?.should be_nil
    end

    it "with_strict_tools sanitizes every function tool" do
      model = Crig::Providers::OpenAI::ResponsesCompletionModel.new(Crig::Providers::OpenAI::Client.new("test-key"), "gpt")
        .with_strict_tools
      request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Hi")
        .tool(Crig::Completion::ToolDefinition.new(
          "get_weather",
          "Get the weather",
          Crig::Providers::OpenAI::WEATHER_TOOL_PARAMS,
        ))
        .build

      payload = model.create_completion_request(request).to_json_value
      tool = payload["tools"].as_a.first

      tool["strict"].should eq(JSON::Any.new(true))
      tool["parameters"]["additionalProperties"].should eq(JSON::Any.new(false))
    end

    # Ported from `responses_api/tests.rs`
    # (`responses_explicit_strict_tool_stays_strict_on_a_default_wire`): a wire
    # that names its own strict tool adds it to the caller's request rather than
    # replacing what the caller asked for, and strictness is per tool.
    it "keeps an explicitly strict wire tool beside the caller's non-strict one" do
      wire = Crig::Providers::OpenAI::OpenAIConfig
        .with_key(Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "test-key")
        .responses("gpt-4o-mini")
        .with_tool(Crig::Providers::OpenAI::ResponsesToolDefinition.strict_function(
          "lookup",
          "Look something up",
          JSON.parse(%({"type":"object","properties":{"q":{"type":"string"}}})),
        ))
      request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Hi")
        .tool(Crig::Completion::ToolDefinition.new(
          "get_weather",
          "Get the weather",
          Crig::Providers::OpenAI::WEATHER_TOOL_PARAMS,
        ))
        .build

      payload = wire.responses_request(request, false).to_json_value
      tools = payload["tools"].as_a

      tools.size.should eq(2)
      tools[0]["strict"].should eq(JSON::Any.new(false))
      tools[1]["strict"].should eq(JSON::Any.new(true))
      tools[1]["parameters"]["additionalProperties"].should eq(JSON::Any.new(false))
    end

    it "with_strict_tools leaves hosted tools unchanged" do
      model = Crig::Providers::OpenAI::ResponsesCompletionModel.new(Crig::Providers::OpenAI::Client.new("test-key"), "gpt")
        .with_strict_tools
      request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Hi")
        .tool(Crig::Completion::ToolDefinition.new(
          "get_weather",
          "Get the weather",
          Crig::Providers::OpenAI::WEATHER_TOOL_PARAMS,
        ))
        .build

      tool = model.create_completion_request(request).to_json_value["tools"].as_a.first
      tool["strict"].should eq(JSON::Any.new(true))

      hosted = Crig::Providers::OpenAI::ResponsesToolDefinition.web_search
      hosted_json = hosted.to_json_value
      hosted_json["strict"]?.should be_nil
    end
  end
end

# Ported from `providers/openai/wire/route/tests.rs`
# (`responses_strict_tools_default_is_an_independent_capability`): a dialect's
# Responses-side strict default is its own capability — it never leaks onto the
# chat route, and a dialect that states none stays non-strict.
describe Crig::Providers::OpenAI::OpenAIConfig do
  describe "the Responses strict-tools default (upstream #2477)" do
    it "is the dialect's own, and independent of the chat route" do
      strict_dialect = Crig::Providers::OpenAI::Wire::Dialect.new(
        name: "strict-probe",
        base_url: "https://strict.invalid/v1",
        api_key_env: "STRICT_PROBE_KEY",
        quirks: Crig::Providers::OpenAI::Wire::Quirks.new(
          responses: Crig::Providers::OpenAI::Wire::ResponsesQuirks.new(
            strict_tools_by_default: true,
          ),
        ),
      )
      config = Crig::Providers::OpenAI::OpenAIConfig.with_key(strict_dialect, "test")

      config.responses("model").strict_tools?.should be_true
      config.chat("model").encode(
        Crig::Completion::Request::CompletionRequest.new(
          chat_history: [Crig::Completion::Message.user("hi")],
        ),
        Crig::Wire::Mode::Unary,
      )
      Crig::Providers::OpenAI::OpenAIConfig.with_key(
        Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "test"
      ).responses("model").strict_tools?.should be_false
    end

    it "normalizes every function tool's schema when it is on" do
      wire = Crig::Providers::OpenAI::OpenAIConfig.with_key(
        Crig::Providers::OpenAI::Wire::Dialects::COPILOT, "test"
      ).responses("gpt-4o-mini")
      wire.strict_tools?.should be_true

      request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Hi")
        .tool(Crig::Completion::ToolDefinition.new(
          "get_weather",
          "Get the weather",
          Crig::Providers::OpenAI::WEATHER_TOOL_PARAMS,
        ))
        .build

      strict = wire.responses_request(request, false).to_json_value["tools"].as_a[0]
      strict["strict"].should eq(JSON::Any.new(true))
      strict["parameters"]["additionalProperties"].should eq(JSON::Any.new(false))

      ordinary = Crig::Providers::OpenAI::OpenAIConfig.with_key(
        Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "test"
      ).responses("gpt-4o-mini").responses_request(request, false).to_json_value["tools"].as_a[0]
      ordinary["strict"].should_not eq(JSON::Any.new(true))
    end
  end
end
