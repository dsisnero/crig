require "../../../spec_helper"

module Crig::Providers::OpenAI::Chat
  # Builds a chat-completions completion whose assistant message carries the
  # given `reasoning` keys, mirroring upstream's `assistant_with_reasoning_keys`.
  def self.assistant_body_with_reasoning_keys(keys : Hash(String, String?)) : JSON::Any
    message = JSON.parse(%({
      "role":"assistant",
      "content":null,
      "tool_calls":[{
        "id":"call_00",
        "type":"function",
        "function":{"name":"search","arguments":"{\\"q\\":\\"rust\\"}"}
      }]
    })).as_h
    keys.each { |key, value| message[key] = JSON::Any.new(value) }
    JSON.parse({
      "id"      => "gen_1",
      "object"  => "chat.completion",
      "created" => 1,
      "model"   => "deepseek-v4.1-flash",
      "choices" => [{"index" => 0, "finish_reason" => "tool_calls", "message" => message}],
      "usage"   => {"prompt_tokens" => 1, "completion_tokens" => 1, "total_tokens" => 2},
    }.to_json)
  end

  def self.decode_with_reasoning_keys(keys : Hash(String, String?)) : Message
    CompletionResponse.from_json_value(assistant_body_with_reasoning_keys(keys)).choices.first.message
  end
end

describe Crig::Providers::OpenAI::Chat::Message do
  describe "dual reasoning key decode (upstream #2636)" do
    {
      ({"reasoning" => "Let me search.", "reasoning_content" => "Let me search."} of String => String?) => "Let me search.",
      ({"reasoning" => "surface", "reasoning_content" => "upstream"} of String => String?) => "upstream",
      ({"reasoning_content" => "upstream", "reasoning" => "surface"} of String => String?) => "upstream",
      ({"reasoning" => "surface"} of String => String?) => "surface",
      ({"reasoning_content" => "upstream"} of String => String?) => "upstream",
      ({} of String => String?) => nil,
      ({"reasoning" => nil, "reasoning_content" => "upstream"} of String => String?) => "upstream",
      ({"reasoning" => "surface", "reasoning_content" => nil} of String => String?) => "surface",
      ({"reasoning" => nil, "reasoning_content" => nil} of String => String?) => nil,
    }.each do |keys, expected|
      it "decodes #{keys.inspect} with reasoning_content winning" do
        message = Crig::Providers::OpenAI::Chat.decode_with_reasoning_keys(keys)

        message.kind.assistant?.should be_true
        message.reasoning_content.should eq(expected)
        message.assistant_content.should be_empty
        message.tool_calls.size.should eq(1)
        message.tool_calls.first.id.should eq("call_00")
        message.tool_calls.first.function.name.should eq("search")
        message.tool_calls.first.function.arguments.to_json.should eq(%({"q":"rust"}))
      end
    end

    it "serializes reasoning decoded from both keys once, under reasoning_content" do
      message = Crig::Providers::OpenAI::Chat.decode_with_reasoning_keys(
        {"reasoning" => "surface", "reasoning_content" => "upstream"}
      )

      wire = message.to_json_value
      wire["reasoning_content"].as_s.should eq("upstream")
      wire["reasoning"]?.should be_nil

      back = Crig::Providers::OpenAI::Chat::Message.from_json_value(wire)
      back.reasoning_content.should eq(message.reasoning_content)
      back.tool_calls.size.should eq(1)
    end
  end
end

describe Crig::Providers::OpenAI::Chat::Streaming::Delta do
  it "decodes the reasoning key as a reasoning_content fallback, as the streamed delta does" do
    both = Crig::Providers::OpenAI::Chat::Streaming::Delta.from_json_value(
      JSON.parse(%({"reasoning":"surface","reasoning_content":"upstream"}))
    )
    both.reasoning_content.should eq("upstream")

    surface = Crig::Providers::OpenAI::Chat::Streaming::Delta.from_json_value(
      JSON.parse(%({"reasoning":"surface"}))
    )
    surface.reasoning_content.should eq("surface")

    none = Crig::Providers::OpenAI::Chat::Streaming::Delta.from_json_value(
      JSON.parse(%({"content":"visible"}))
    )
    none.reasoning_content.should be_nil
  end
end
