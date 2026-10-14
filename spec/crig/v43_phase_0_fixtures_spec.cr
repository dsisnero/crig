require "../spec_helper"

module Crig::V43Phase0Fixtures
  def self.read(name : String) : String
    File.read(File.join(__DIR__, "..", "fixtures", "v43", name))
  end
end

describe "v0.43 phase 0 fixture corpus" do
  it "keeps an absent usage counter distinct from a reported zero" do
    usage = JSON.parse(Crig::V43Phase0Fixtures.read("usage_counter_presence.json"))

    usage["absent_counter"]["total_tokens"]?.should be_nil
    usage["zero_counter"]["total_tokens"].as_i.should eq(0)
    usage["merged_partial"]["total_tokens"].as_i.should eq(15)
  end

  it "rejects empty turns at the request boundary, not at construction" do
    boundary = JSON.parse(Crig::V43Phase0Fixtures.read("empty_turn_boundary.json"))

    boundary["constructible_empty_request"]["chat_history"].as_a.should be_empty
    errors = boundary["boundary_errors"]
    errors["empty_chat_history"].as_s.should contain("empty chat history")
    errors["empty_assistant_content"].as_s.should contain("assistant message at index 1")
    errors["empty_tool_result"].as_s.should contain("tool result for `add`")
  end

  it "decodes a frame independently of the transport that produced it" do
    wire = JSON.parse(Crig::V43Phase0Fixtures.read("wire_decoder_fold.json"))

    wire["operation"].as_s.should eq("completion")
    wire["wire"].as_s.should eq("openai_chat")
    wire["transport"].as_s.should eq("reqwest")
    wire["decode_is_transport_independent"].as_bool.should be_true
    wire["decoded"]["response_id"].as_s.should eq("chatcmpl_1")
    JSON.parse(wire["frame"]["value"].as_s)["id"].as_s.should eq("chatcmpl_1")
  end

  it "writes provider, request id, and raw response exactly once" do
    identity = JSON.parse(Crig::V43Phase0Fixtures.read("driver_written_identity.json"))

    identity["written_once"].as_bool.should be_true
    identity["provider"].as_s.should eq("openai")
    identity["identity"]["provider_request_id"].as_s.should eq(identity["provider_request_id"].as_s)
    identity["identity"]["response_id"].as_s.should eq("resp_1")
    identity["raw_response"]["id"].as_s.should eq("chatcmpl_123")
  end

  it "records the transcript rejection rules for empty and malformed turns" do
    transcript = JSON.parse(Crig::V43Phase0Fixtures.read("transcript_validator.json"))

    transcript["valid"].as_a.size.should eq(2)
    rejections = transcript["rejections"]
    rejections["consecutive_assistant"]["index"].as_i.should eq(2)
    rejections["unanswered_tool_call"]["call_id"].as_s.should eq("call_1")
    rejections["orphan_tool_result"]["call_id"].as_s.should eq("call_9")
    rejections["orphan_tool_result"]["error"].as_s.should contain("answers no call")
  end

  it "captures a lifecycle preserving reasoning and message phase" do
    frames = Crig::V43Phase0Fixtures.read("openai_responses_lifecycle.sse")
      .lines
      .select(&.starts_with?("data: "))
      .map { |line| JSON.parse(line.lchop("data: ").strip) }

    frames.first["type"].as_s.should eq("response.output_item.added")
    frames.first["item"]["type"].as_s.should eq("reasoning")
    frames[1]["type"].as_s.should eq("response.reasoning_summary_text.delta")
    message = frames.find { |frame| frame["item"]?.try(&.["type"]?) == "message" }
    message.not_nil!["item"]["phase"].as_s.should eq("final_answer")
    frames.last["type"].as_s.should eq("response.completed")
    frames.last["response"]["usage"]["total_tokens"].as_i.should eq(15)
  end

  it "preserves a rejected websocket-upgrade status, headers, request id, and body" do
    rejection = JSON.parse(Crig::V43Phase0Fixtures.read("websocket_handshake_rejection.json"))

    rejection["status"].as_i.should eq(401)
    rejection["headers"]["x-request-id"].as_s.should eq("req_websocket_1")
    rejection["request_id"].as_s.should eq("req_websocket_1")
    rejection["body"]["error"]["code"].as_s.should eq("invalid_api_key")
  end
end
