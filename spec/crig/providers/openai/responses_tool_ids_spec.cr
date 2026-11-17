require "../../../spec_helper"

# Ported from `providers/openai/responses_api/mod.rs`'s `TryFrom` for
# `ResponsesRequestParams` (upstream #2617): the request plans every function
# call and output id through `WireIds`, so an id rig issued replays as a
# request-local alias no provider id of the request uses, and each output
# answers the call it belongs to.
private def responses_tool_ids_body(history : Array(Crig::Completion::Message)) : Array(JSON::Any)
  request = Crig::Completion::Request::CompletionRequest.new(chat_history: history)
  built = Crig::Providers::OpenAI::ResponsesRequestBuilder.new("gpt-5.4").build(request)
  built.input.to_a.map(&.to_json_value)
end

private def responses_tool_ids_function : Crig::Completion::ToolFunction
  Crig::Completion::ToolFunction.new("lookup", JSON.parse(%({"city":"Paris"})))
end

private def responses_tool_ids_assistant(calls : Array(Crig::Completion::ToolCall)) : Crig::Completion::Message
  parts = calls.map do |call|
    Crig::Completion::AssistantContent.new(
      Crig::Completion::AssistantContent::Kind::ToolCall,
      nil,
      call,
    ).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)
  end
  Crig::Completion::Message.new(Crig::Completion::Message::Role::Assistant, parts)
end

private def responses_tool_ids_user(result : Crig::Completion::ToolResult) : Crig::Completion::Message
  Crig::Completion::Message.new(
    Crig::Completion::Message::Role::User,
    [
      Crig::Completion::UserContent.new(
        Crig::Completion::UserContent::Kind::ToolResult,
        tool_result: result,
      ).as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
    ],
  )
end

describe Crig::Providers::OpenAI::ResponsesRequestBuilder do
  describe "request-local tool ids (upstream #2617)" do
    it "plans a rig-issued call's alias around a provider id and pairs each output" do
      function = responses_tool_ids_function
      # A call rig issued (no provider handle) and one the provider named.
      generated = Crig::Completion::ToolCall.new("", function)
      provider = Crig::Completion::ToolCall.from_dual_wire("", "tool-0", function)

      items = responses_tool_ids_body([
        responses_tool_ids_assistant([generated, provider]),
        responses_tool_ids_user(
          generated.result([Crig::Completion::ToolResultContent.text("A")])
        ),
        responses_tool_ids_user(
          provider.result([Crig::Completion::ToolResultContent.text("B")])
        ),
      ])

      calls = items.select { |item| item["type"].as_s == "function_call" }
      outputs = items.select { |item| item["type"].as_s == "function_call_output" }

      calls.size.should eq(2)
      outputs.size.should eq(2)

      aliased = calls[0]["call_id"].as_s
      provider_id = calls[1]["call_id"].as_s

      # The provider's id is sent as it is; the rig-issued one becomes a
      # request-local alias that avoids it.
      provider_id.should eq("tool-0")
      aliased.should_not eq(provider_id)
      aliased.should start_with("tool-")

      # Each output answers its own call, in source order.
      outputs[0]["call_id"].as_s.should eq(aliased)
      outputs[1]["call_id"].as_s.should eq(provider_id)
    end

    it "keeps a provider call's own ids untouched" do
      call = Crig::Completion::ToolCall.from_dual_wire("fc_item", "call_abc", responses_tool_ids_function)

      items = responses_tool_ids_body([
        responses_tool_ids_assistant([call]),
        responses_tool_ids_user(
          call.result([Crig::Completion::ToolResultContent.text("A")])
        ),
      ])

      items[0]["call_id"].as_s.should eq("call_abc")
      items[0]["id"].as_s.should eq("fc_item")
      items[1]["call_id"].as_s.should eq("call_abc")
    end
  end
end
