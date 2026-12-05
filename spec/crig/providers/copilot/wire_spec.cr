require "../../../spec_helper"

# Ported from `providers/copilot/wire/tests.rs` (v0.44.0): Copilot's completion
# wire is a stored value — the route's wire plus the conversation intent — and
# a wire a host reloaded still stamps the editor envelope it was built with.
private alias CopilotWire = Crig::Providers::Copilot::CopilotWire
private alias CopilotIntent = Crig::Providers::Copilot::Intent
private alias OpenAiWire = Crig::Providers::OpenAI::Wire::OpenAiWire

private def copilot_wire_prompt : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("say hi")],
  )
end

# The request one `encode` produced, for the envelope assertions.
private def copilot_wire_encoded(wire : CopilotWire) : HTTP::Request
  wire.encode(copilot_wire_prompt, Crig::Wire::Mode::Unary).as(Crig::Wire::Encoded).request
end

describe CopilotWire do
  it "keeps a manual wrapper's envelope after deserialization" do
    manual = Crig::Providers::OpenAI::OpenAIConfig.new("manual-token")
    [
      OpenAiWire.of(manual.chat("model")),
      OpenAiWire.of(manual.responses("model")),
    ].each do |shared|
      wire = CopilotWire.new(shared, CopilotIntent::Edits)
      reloaded = CopilotWire.from_json(wire.to_json)
      # The credential does not travel with a stored wire, so a host supplies it
      # again; the intent does.
      reloaded.intent.should eq(CopilotIntent::Edits)
      reloaded = reloaded.with_api_key("manual-token")

      [wire, reloaded].each do |encoded_wire|
        request = copilot_wire_encoded(encoded_wire)
        request.headers["copilot-integration-id"].should eq("vscode-chat")
        request.headers["openai-intent"].should eq("conversation-edits")
        request.headers["Authorization"].should eq("Bearer manual-token")
        # The envelope replaces the shared credential header rather than
        # appending a second one.
        request.headers.get("Authorization").size.should eq(1)
      end
    end
  end

  it "stores the configuration without its credential" do
    config = Crig::Providers::Copilot::CopilotConfig.new("tid=super-secret-session-token")
    stored = config.to_json

    stored.should contain(Crig::Wire::Secret::REDACTED)
    stored.should_not contain("super-secret")
    # A redacted credential reloads empty: the host supplies it again.
    reloaded = Crig::Providers::Copilot::CopilotConfig.from_json(stored)
    reloaded.base_url.should eq(config.base_url)
    reloaded.api_key.should eq(Crig::Wire::Secret.new)
  end
end
