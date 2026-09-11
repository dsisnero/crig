require "../spec_helper"

module Crig::V42Phase0Fixtures
  def self.read(name : String) : String
    File.read(File.join(__DIR__, "..", "fixtures", "v42", name))
  end
end

describe "v0.42 phase 0 fixture corpus" do
  it "records tagged and legacy assistant-content migration shapes" do
    tagged = JSON.parse(Crig::V42Phase0Fixtures.read("assistant_content_tagged.json"))
    legacy = JSON.parse(Crig::V42Phase0Fixtures.read("assistant_content_legacy_untagged.json"))

    tagged["type"].as_s.should eq("text")
    tagged["additional_params"]["citations"].as_a.map(&.as_s).should eq(["citation-1"])
    legacy["type"]?.should be_nil
    legacy["text"].as_s.should eq("legacy text")
  end

  it "keeps internal, provider, item, response, and transport identities distinct" do
    identities = JSON.parse(Crig::V42Phase0Fixtures.read("response_and_tool_identities.json"))
    tool_call = identities["tool_call"]
    response = identities["response"]

    tool_call["id"].as_s.should eq("call_abc")
    tool_call["provider"]["call_id"].as_s.should eq("call_abc")
    tool_call["provider"]["item_id"].as_s.should eq("fc_123")
    response["message_id"].as_s.should eq("msg_123")
    response["response_id"].as_s.should eq("resp_123")
    response["provider_request_id"].as_s.should eq("req_123")
  end

  it "captures a valid lifecycle and a schema-defective known SSE frame" do
    frames = Crig::V42Phase0Fixtures.read("openai_responses_lifecycle.sse")
      .lines
      .select(&.starts_with?("data: "))
      .map { |line| JSON.parse(line.lchop("data: ").strip) }

    frames.first["type"].as_s.should eq("response.output_item.added")
    frames[1]["type"].as_s.should eq("response.function_call_arguments.delta")
    frames[2]["type"].as_s.should eq("response.output_item.done")
    frames.last["part"]["type"].as_s.should eq("output_text")
    frames.last["part"]["text"].as_i.should eq(42)
  end

  it "preserves rejected websocket-upgrade status, headers, request id, and body" do
    rejection = JSON.parse(Crig::V42Phase0Fixtures.read("openai_websocket_rejection.json"))

    rejection["status"].as_i.should eq(401)
    rejection["headers"]["x-request-id"].as_s.should eq("req_websocket_1")
    rejection["body"]["error"]["code"].as_s.should eq("invalid_api_key")
  end
end
