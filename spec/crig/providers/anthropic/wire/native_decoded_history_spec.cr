require "../../../../spec_helper"
require "../../../../support/messages_native_history"
private alias MDH = MessagesNativeHistory

describe "decoded Messages native history" do
  it "preserves containers and caller identity after a fallback drops and a call is edited" do
    content = JSON.parse(%([{"type":"fallback","model":"claude-sonnet-4-6"},{"type":"tool_use","id":"toolu_1","name":"add","input":{"x":1},"caller":{"type":"code_execution_20250825","tool_id":"srvtoolu_1"}}])).as_a
    response = MDH.decode([MDH.whole(content, "tool_use", JSON.parse(%({"container":{"id":"container_1","expires_at":"2026-10-03T00:00:00Z"}})))], false)
    MDH.sent(response)["container"].as_s.should eq("container_1")
    call = response.choice[1].tool_call || raise "call"
    call.function = MDH::C::ToolFunction.new("add", JSON.parse(%({"x":5})))
    response.choice[1] = MDH::C::AssistantContent.new(MDH::C::AssistantContent::Kind::ToolCall, tool_call: call)
    body = MDH.sent(response)
    body["container"].as_s.should eq("container_1")
    body["messages"][1]["content"].should eq(JSON.parse(%([{"type":"tool_use","id":"toolu_1","name":"add","input":{"x":5},"caller":{"type":"code_execution_20250825","tool_id":"srvtoolu_1"}}])))
  end

  it "retains a paused running server tool as opaque replayable content" do
    content = JSON.parse(%([{"type":"text","text":"Searching."},{"type":"server_tool_use","id":"srvtoolu_1","name":"web_search","input":{"query":"rig"}}])).as_a
    response = MDH.decode([MDH.whole(content, "pause_turn")], false)
    response.choice[1].kind.opaque?.should be_true
    MDH.sent(response, next_turn: false)["messages"][1]["content"][1].should eq(content[1])
  end

  it "never replays a hosted result after its use was removed" do
    content = JSON.parse(%([{"type":"server_tool_use","id":"srvtoolu_1","name":"web_search","input":{"query":"rig"}},{"type":"web_search_tool_result","tool_use_id":"srvtoolu_1","content":[{"type":"web_search_result","url":"https://x","title":"x","encrypted_content":"e"}]},{"type":"text","text":"done"}])).as_a
    response = MDH.decode([MDH.whole(content)], false)
    response.choice.delete_at(0)
    MDH.sent(response)["messages"][1]["content"].should eq(JSON.parse(%([{"type":"text","text":"done"}])))
  end

  it "spells idless decoded calls and their results with the same local alias" do
    [MDH::A::Wire::Dialects::ANTHROPIC, MDH::A::Wire::Dialects::MINIMAX].each do |dialect|
      wire = MDH.wire(dialect)
      [JSON.parse(%({"type":"tool_use","id":"","name":"add","input":{"x":1}})), JSON.parse(%({"type":"tool_use","name":"add","input":{"x":1}}))].each do |item|
        response = MDH.decode([MDH.whole([item], "tool_use")], false, wire)
        response.choice[0].tool_call.try(&.id.local?).should be_true
        body = MDH.sent(response, wire)
        id = body["messages"][1]["content"][0]["id"]
        id.should eq(body["messages"][2]["content"][0]["tool_use_id"])
        id.as_s.should eq("tool-0")
      end
    end
  end

  it "keeps blank text canonical without a native item and omits it from requests" do
    response = MDH.decode([MDH.whole(JSON.parse(%([{"type":"text","text":"  "},{"type":"text","text":"real answer"}])).as_a)], false)
    response.choice[0].native_item.should be_nil
    MDH.sent(response)["messages"][1]["content"].should eq(JSON.parse(%([{"type":"text","text":"real answer"}])))
  end

  it "keeps both signed progress thinking blocks in order under each display and mode" do
    wire = MDH.wire(model: "claude-opus-5-5")
    ["", "Confirmed the retry path never refreshes the expired token. Editing auth.py to add the refresh call."].each do |update|
      items = JSON.parse([{"type" => "thinking", "thinking" => "", "signature" => "EqMBCkYICxIM-reasoning"}, {"type" => "thinking", "thinking" => update, "signature" => "Es8CCkYICxIM-update"}, {"type" => "tool_use", "id" => "toolu_01D7FLrfh4GYq7yT1ULFeyMV", "name" => "edit_file", "input" => {"path" => "auth.py", "content" => "..."}}].to_json).as_a
      [false, true].each do |streamed|
        blocks = items.map_with_index do |item, index|
          start = item.as_h.dup
          if item["type"].as_s == "thinking"
            start["thinking"] = JSON::Any.new("")
            start["signature"] = JSON::Any.new("")
            deltas = [JSON.parse({"type" => "thinking_delta", "thinking" => item["thinking"]}.to_json), JSON.parse({"type" => "signature_delta", "signature" => item["signature"]}.to_json)]
          else
            start["input"] = JSON.parse("{}")
            deltas = [JSON.parse({"type" => "input_json_delta", "partial_json" => item["input"].to_json}.to_json)]
          end
          MDH.block(index, JSON::Any.new(start), deltas)
        end
        response = MDH.decode(streamed ? MDH.reply(blocks, "tool_use") : [MDH.whole(items, "tool_use")], streamed, wire)
        response.choice.compact_map(&.native_item).should eq(items)
        MDH.sent(response, wire)["messages"][1]["content"].should eq(JSON::Any.new(items))
      end
    end
  end
  it "replays signed thinking under the binding beta and canonicalizes a changed context without binding" do
    item = JSON.parse(%({"type":"thinking","thinking":"plan","signature":"sig"}))
    %w[claude-opus-5-5 claude-sonnet-4-6 claude-sonnet-5-5].each do |model|
      wire = MDH.wire(model: model)
      binds = model != "claude-sonnet-4-6"
      tools = %w[add mul].map { |name| MDH::C::ToolDefinition.new(name, "tool", JSON.parse(%({"type":"object","properties":{}}))) }
      made = MDH::C::Request::CompletionRequest.new(chat_history: [MDH::C::Message.user("hello")], tools: tools.first(1), max_tokens: 32)
      response = MDH.decode([MDH.whole([item, JSON.parse(%({"type":"text","text":"done"}))])], false, wire, made)
      turn = response.message || raise "turn"
      history = [MDH::C::Message.user("go"), turn, MDH::C::Message.user("next")]
      [{nil, true}, {"between_tools", !binds}].each do |mode, kept|
        params = mode ? JSON.parse({"thinking" => {"type" => mode}}.to_json) : nil
        request = MDH::C::Request::CompletionRequest.new(chat_history: history, tools: tools, additional_params: params, max_tokens: 32)
        prepared = Crig::Operation::Completion.new.prepare(request, wire.describe)
        encoded = wire.encode(prepared, Crig::Wire::Mode::Unary)
        body = JSON.parse(String.new(encoded.body.bytes || raise "body"))
        body["messages"][1]["content"][0].should eq(kept ? item : JSON.parse(%({"type":"text","text":"plan"})))
        if mode
          body["thinking"].should eq(JSON.parse(%({"type":"between_tools"})))
        elsif binds
          body["thinking"].should eq(JSON.parse(%({"type":"adaptive","block_binding":{"prefix_mismatch_behavior":"drop_block"}})))
        else
          body.as_h.has_key?("thinking").should be_false
        end
        encoded.request.headers["anthropic-beta"]?.should eq(binds && !mode ? "thinking-binding-controls-2026-08-01" : nil)
      end
    end
  end
end
