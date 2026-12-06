require "../../spec_helper"

class StreamTerminalMetadataModel
  include Crig::Completion::CompletionModel

  def completion(request : Crig::Completion::Request::CompletionRequest)
    Crig::Completion::CompletionResponse(String).new(
      [Crig::Completion::AssistantContent.text("fallback")],
      Crig::Completion::Usage.new,
      "fallback",
    )
  end

  def stream(request : Crig::Completion::Request::CompletionRequest)
    SpecNative.text_reply(
      "streamed",
      usage: Crig::Completion::Usage.new(output_tokens: 3),
      response_id: "resp_stream",
      provider: "scripted",
      model: "scripted-model",
      finish_reason: Crig::Completion::FinishReason.from_wire("length"),
      raw: JSON.parse(%({"id":"resp_stream"})),
      request_id: "req_stream",
    )
  end

  def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
    Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt)
  end
end

module Crig
  describe "streaming prompt terminal metadata" do
    it "retains the reply's terminal metadata on the final prompt response" do
      agent = AgentBuilder(StreamTerminalMetadataModel).new(StreamTerminalMetadataModel.new).build
      response = agent.stream_prompt("hello").send_items.items.last.final_response.not_nil!
      metadata = response.response_metadata.not_nil!

      metadata.provider.should eq("scripted")
      metadata.identity.response_id.should eq("resp_stream")
      metadata.identity.provider_request_id.should eq("req_stream")
      metadata.model.should eq("scripted-model")
      metadata.finish_reason.not_nil!.kind.length?.should be_true
      metadata.raw.should eq(JSON.parse(%({"id":"resp_stream"})))
    end
  end
end
