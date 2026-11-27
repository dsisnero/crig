require "../../../spec_helper"

describe "Native provenance values (v0.44 completion/message/native.rs)" do
  it "serializes an API transparently and compares owned names by value" do
    api = Crig::Completion::Api.from_static("anthropic.messages")
    api.as_str.should eq("anthropic.messages")
    api.to_s.should eq("anthropic.messages")
    api.to_json.should eq(%("anthropic.messages"))
    Crig::Completion::Api.from_json(api.to_json).should eq(api)
    Set{api, Crig::Completion::Api.new("anthropic.messages")}.size.should eq(1)
  end

  it "omits absent origin metadata and matches exactly the requested route" do
    origin = Crig::Completion::Origin.new("anthropic.messages", "anthropic", "claude")
    JSON.parse(origin.to_json).should eq(JSON.parse(%({"api":"anthropic.messages","provider":"anthropic","model":"claude"})))
    Crig::Completion::Origin.from_json(origin.to_json).should eq(origin)
    origin.same_model?(Crig::Completion::Api.new("anthropic.messages"), "anthropic", "claude").should be_true
    origin.same_model?(Crig::Completion::Api.new("openai.chat"), "anthropic", "claude").should be_false
    origin.same_model?(origin.api, "gateway", "claude").should be_false
    origin.same_model?(origin.api, "anthropic", "claude-other").should be_false
  end

  it "round trips response metadata and context without changing requested-model identity" do
    origin = Crig::Completion::Origin.new("openai.chat", "openai", "requested")
    origin.response_model = "reported"
    origin.response_id = "response_1"
    origin.context = Crig::Completion::Fingerprint.of({"system" => "hello"})
    loaded = Crig::Completion::Origin.from_json(origin.to_json)
    loaded.should eq(origin)
    loaded.same_model?(origin.api, "openai", "requested").should be_true
    loaded.same_model?(origin.api, "openai", "reported").should be_false
  end

  it "stores a native item verbatim with its canonical fingerprint" do
    item = JSON.parse(%({"type":"function_call","id":"fc_1","extra":[1,true,null]}))
    fingerprint = Crig::Completion::Fingerprint.of({"text" => "hi"})
    native = Crig::Completion::Native.new(item, fingerprint)
    Crig::Completion::Native.from_json(native.to_json).should eq(native)
    Crig::Completion::Native.lenient(JSON.parse(native.to_json)).should eq(native)
    JSON.parse(native.to_json)["item"].should eq(item)
  end

  it "reads malformed stored native metadata as absent" do
    ["1234", %("not hex"), "null"].each do |fingerprint|
      stored = JSON.parse(%({"item":{"id":"msg_1"},"fingerprint":#{fingerprint}}))
      Crig::Completion::Native.lenient(stored).should be_nil
    end
    ["null", "{}", "[]", %({"fingerprint":"0000000000000000"})].each do |stored|
      Crig::Completion::Native.lenient(JSON.parse(stored)).should be_nil
    end
  end

  it "retains an opaque item's replay verdict and reads only a string type" do
    opaque = Crig::Completion::Opaque.new(JSON.parse(%({"type":"web_search_call","id":"ws_1"})), true)
    opaque.kind.should eq("web_search_call")
    Crig::Completion::Opaque.from_json(opaque.to_json).should eq(opaque)
    ["null", "[]", "1", %({"type":1}), "{}"].each do |item|
      opaque = Crig::Completion::Opaque.new(JSON.parse(item), false)
      opaque.kind.should be_nil
      JSON.parse(opaque.to_json)["replay"].as_bool.should be_false
    end
  end
end
