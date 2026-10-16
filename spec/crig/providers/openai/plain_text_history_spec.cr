require "../../../spec_helper"

# Ported from `providers/openai/completion/tests.rs` (upstream #2613).
private def sanitize(messages : Array(JSON::Any)) : Array(JSON::Any)
  Crig::Providers::OpenAI::Chat.sanitize_plain_text_history(messages, {"\n", true}, false, true)
end

private def messages(*jsons : String) : Array(JSON::Any)
  jsons.map { |json| JSON.parse(json) }.to_a
end

describe "OpenAI Chat plain-text history (v0.43)" do
  it "strips the tool exchange and keeps alternation" do
    result = sanitize(messages(
      %({"role":"user","content":"Look up the label."}),
      %({"role":"assistant","tool_calls":[{"id":"call_1","type":"function","function":{"name":"lookup","arguments":"{}"}}]}),
      %({"role":"tool","tool_call_id":"call_1","content":"crimson"}),
      %({"role":"assistant","content":[{"type":"text","text":"The label is crimson."}],"reasoning_content":"thinking"}),
      %({"role":"user","content":"Thanks!"}),
    ))

    result.map { |message| message["role"].as_s }.should eq(["user", "assistant", "user"])
    result[1]["content"].as_s.should eq("The label is crimson.")
    result[1]["reasoning_content"]?.should be_nil
    result[1]["tool_calls"]?.should be_nil
  end

  it "merges consecutive user messages" do
    result = sanitize(messages(
      %({"role":"user","content":"Look it up."}),
      %({"role":"assistant","tool_calls":[{"id":"call_1","type":"function","function":{"name":"lookup","arguments":"{}"}}]}),
      %({"role":"tool","tool_call_id":"call_1","content":"crimson"}),
      %({"role":"user","content":"Ask again."}),
    ))

    result.size.should eq(1)
    result[0]["role"].as_s.should eq("user")
    result[0]["content"].as_s.should eq("Look it up.\nAsk again.")
  end

  it "merges consecutive assistant messages" do
    result = sanitize(messages(
      %({"role":"assistant","content":"First."}),
      %({"role":"tool","tool_call_id":"c","content":"x"}),
      %({"role":"assistant","content":"Second."}),
    ))

    result.size.should eq(1)
    result[0]["content"].as_s.should eq("First.\nSecond.")
  end

  it "treats refusals as text when flattening content parts" do
    content = Crig::Providers::OpenAI::Chat.flatten_text_content_parts(
      JSON.parse(%([{"type":"text","text":"Partly:"},{"type":"refusal","refusal":"I cannot help with that."}])),
      "\n",
      true,
    )
    content.as_s.should eq("Partly:\nI cannot help with that.")
  end
end
