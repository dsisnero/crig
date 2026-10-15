require "../../../spec_helper"

# Ported from `providers/openai/completion/tests.rs`
# `request_conversion_omits_response_format_on_initial_tool_turn` and
# `request_conversion_restores_response_format_after_tool_result` (upstream #2613).
private def schema
  JSON.parse(%({"title":"WeatherResponse","type":"object","properties":{"city":{"type":"string"},"weather":{"type":"string"}},"required":["city","weather"]}))
end

private def weather_tool
  Crig::Completion::ToolDefinition.new("weather", "Get the weather", JSON.parse(%({"type":"object","properties":{"city":{"type":"string"}},"required":["city"]})))
end

private def tool_call_message
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::Assistant,
    [Crig::Completion::AssistantContent.tool_call("call_1", "weather", JSON.parse(%({"city":"London"})))] of (Crig::Completion::UserContent | Crig::Completion::AssistantContent),
  )
end

private def tool_result_message
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::User,
    [Crig::Completion::UserContent.new(
      Crig::Completion::UserContent::Kind::ToolResult,
      tool_result: Crig::Completion::ToolResult.new("call_1", "weather", [Crig::Completion::ToolResultContent.text("22C")]),
    )] of (Crig::Completion::UserContent | Crig::Completion::AssistantContent),
  )
end

private def chat_request_with_tools(history : Array(Crig::Completion::Message))
  request = Crig::Completion::Request::CompletionRequest.new(history, tools: [weather_tool], output_schema: schema)
  params = Crig::Providers::OpenAI::Chat::OpenAIRequestParams.new("gpt-4o-mini", request)
  Crig::Providers::OpenAI::Chat::CompletionRequest.from_openai_request_params(params)
end

private def response_format(request : Crig::Providers::OpenAI::Chat::CompletionRequest)
  request.additional_params.try { |params| params["response_format"]? }
end

describe "OpenAI Chat response_format deferral (v0.43)" do
  it "omits response_format on the initial tool turn" do
    chat = chat_request_with_tools([Crig::Completion::Message.user("Hello, whats the weather in London?")])
    response_format(chat).should be_nil
  end

  it "restores response_format once a tool result exists" do
    chat = chat_request_with_tools([
      Crig::Completion::Message.user("Hello, whats the weather in London?"),
      tool_call_message,
      tool_result_message,
    ])
    response_format(chat).should_not be_nil
  end
end
