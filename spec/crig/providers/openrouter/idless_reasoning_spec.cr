require "../../../spec_helper"

describe "OpenRouter id-less encrypted reasoning" do
  it "serializes plain assistant reasoning under the OpenRouter reasoning key" do
    message = Crig::Providers::OpenRouter::Message.assistant(
      [] of Crig::Providers::OpenAI::Chat::AssistantContent,
      reasoning: "thinking it through",
    )

    serialized = message.to_json_value
    serialized["reasoning"].as_s.should eq("thinking it through")
    serialized["reasoning_content"]?.should be_nil
  end

  it "emits encrypted reasoning with no fabricated provider id" do
    response = Crig::Providers::OpenRouter.send_compatible_streaming_response(<<-SSE)
data: {"id":"gen-reasoning","model":"openrouter/test","choices":[{"index":0,"delta":{"reasoning_details":[{"type":"reasoning.encrypted","id":null,"format":null,"index":0,"data":"enc_blob"}]}}]}

data: [DONE]
SSE

    item = response.consume.find(&.kind.reasoning?).not_nil!
    reasoning = item.reasoning.not_nil!
    reasoning.id.should be_nil
    reasoning.content.first.kind.encrypted?.should be_true
    reasoning.content.first.data.should eq("enc_blob")
  end
end
