require "../../../spec_helper"

# OpenRouter's assistant message as a reply reports it (upstream
# `providers/openrouter/completion/tests.rs`'s
# `test_message_assistant_without_reasoning_details`). The gateway omits
# `reasoning_details` on a plain answer and spells the two "nothing here" fields
# as null, so a message must decode without inventing reasoning parts.
private alias ORMessage = Crig::Providers::OpenRouter::Message

describe ORMessage do
  it "decodes an assistant reply that carries no reasoning details" do
    message = ORMessage.from_json_value(JSON.parse(%({
      "role": "assistant",
      "content": "Hello world",
      "refusal": null,
      "reasoning": null
    })))

    message.kind.assistant?.should be_true
    message.assistant_content.size.should eq(1)
    message.assistant_content.first.text.should eq("Hello world")
    message.reasoning_details.should be_empty
  end
end
