require "../../spec_helper"

private def mira_native_reply(body : String, accept_unknown : Bool = false)
  wire = Crig::Providers::Mira.new("key").config.completion("mira-1")
  model = Crig::Driver::Model.new(wire, WireSpecStreamTransport.new(stream_frames(body)))
  request = Crig::Completion::Request::CompletionRequest.new(chat_history: [Crig::Completion::Message.user("q")], accept_unknown_finish_reasons: accept_unknown)
  model.call(request)
end

describe "Mira shared wire replies" do
  it "normalizes known finish reasons and preserves explicitly accepted unknown reasons" do
    {
      "stop"           => Crig::Completion::FinishReason::Kind::Stop,
      "length"         => Crig::Completion::FinishReason::Kind::Length,
      "max_tokens"     => Crig::Completion::FinishReason::Kind::Length,
      "tool_calls"     => Crig::Completion::FinishReason::Kind::ToolCalls,
      "function_call"  => Crig::Completion::FinishReason::Kind::ToolCalls,
      "content_filter" => Crig::Completion::FinishReason::Kind::ContentFilter,
      "ERROR_UPSTREAM" => Crig::Completion::FinishReason::Kind::Other,
    }.each do |wire, expected|
      response = mira_native_reply(%({"id":"resp_123","object":"chat.completion","model":"reported","choices":[{"index":0,"message":{"role":"assistant","content":"done"},"finish_reason":"#{wire}"}]}), accept_unknown: true)
      response.finish_reason.try(&.kind).should eq(expected)
      response.finish_reason.try(&.other).should eq("ERROR_UPSTREAM") if wire == "ERROR_UPSTREAM"
    end
  end

  it "keeps structured identity and a bare string's exact lack of metadata" do
    structured = mira_native_reply(%({"id":"resp_123","object":"chat.completion","model":"reported","choices":[{"index":0,"message":{"role":"assistant","content":"done"},"finish_reason":"stop"}]}))
    simple = mira_native_reply(%("done"))
    structured.response_id.should eq("resp_123")
    structured.origin.model.should eq("mira-1")
    structured.origin.response_model.should eq("reported")
    simple.response_id.should be_nil
    simple.origin.response_model.should be_nil
    simple.finish_reason.try(&.kind.stop?).should be_true
  end
end
