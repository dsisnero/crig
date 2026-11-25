require "../../../spec_helper"

# Ported from `providers/xiaomimimo/extension/tests.rs` (upstream v0.44 #2750):
# MiMo's extras, read from replies built here because no MiMo reply is recorded.
# Both upstream cells reach their extras through the response's `ReplyExtras`
# door, which is Phase 5's, so each row stays `missing` and is registered there;
# what the port can pin today — the reads themselves — is these two cells.

private alias MimoExtras = Crig::Providers::XiaomiMimo::XiaomiMimoExtras
private alias MimoExtension = Crig::Providers::XiaomiMimo::Extension
private alias Mimo = Crig::Providers::XiaomiMimo

describe "Xiaomi MiMo's provider extension" do
  it "names its provider, its options and its extras" do
    MimoExtension::PROVIDER.should eq("xiaomimimo")
    Crig::Providers::Registry::ProviderId.catalog(MimoExtension::PROVIDER).should_not be_nil
    MimoExtension::Options.new.provider.should eq(MimoExtension::PROVIDER)
    # It has no typed request option, so nothing is written and the request
    # carries no entry for it.
    MimoExtension::Options.new.sections.should be_empty
    Crig::Completion::Options::ProviderOptions.new.set(MimoExtension::Options.new).empty?.should be_true
  end

  # No MiMo recording exists, so the reply is built here: a Chat reply whose
  # message carries a citation.
  it "reads a chat reply's annotations" do
    citation = JSON.parse(
      %({"type": "url_citation", "url_citation": {"url": "https://www.rust-lang.org", "title": "Rust"}}),
    )
    raw = JSON.parse(
      %({"choices": [{"message": {"annotations": [#{citation.to_json}]}}]}),
    )
    extras = MimoExtras.from_reply("openai.chat", raw)
    extras.annotations.should eq([citation])
    # The Messages route's fields are not on this one.
    extras.stop_reason.should be_nil
  end

  # Built here too: no MiMo Messages reply is recorded. The stop fields come
  # through the reader the Anthropic family shares, and another API's document
  # reads an empty view rather than failing (upstream's `Ok(default)`).
  it "reads the Messages stop fields" do
    reply = JSON.parse(%({
      "type": "message", "id": "msg_1", "model": "#{Mimo::MIMO_V2_FLASH}", "role": "assistant",
      "content": [{"type": "text", "text": "alpha"}],
      "stop_reason": "stop_sequence", "stop_sequence": "alpha",
      "usage": {"input_tokens": 1, "output_tokens": 1}
    }))
    extras = MimoExtras.from_reply("anthropic.messages", reply)
    extras.stop_reason.should eq("stop_sequence")
    extras.stop_sequence.should eq("alpha")
    extras.annotations.should be_nil

    # Any other API reads nothing at all; it is not an error.
    other = MimoExtras.from_reply("gemini.generate_content", JSON.parse("{}"))
    other.annotations.should be_nil
    other.stop_reason.should be_nil
    other.stop_sequence.should be_nil
  end
end
