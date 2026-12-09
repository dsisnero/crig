require "../../../spec_helper"

# Upstream `providers/openai/wire/modality.rs` refuses a `base64` reply: nothing
# in the port decodes one, so the wire rejects the request before sending it
# rather than failing on a reply it cannot read. The adapter that used to guard
# this retired with the trait (13D); the wire carries the rule.
private alias OpenAIEncoding = Crig::Providers::OpenAI::EncodingFormat

describe "OpenAI's embedding wire and the base64 encoding format" do
  it "refuses base64 before the request is sent" do
    client = Crig::Providers::OpenAI::Client.new("sk-test")
    wire = client.config.embedding(Crig::Providers::OpenAI::TEXT_EMBEDDING_3_SMALL, 1536)
      .with_encoding_format(OpenAIEncoding::Base64)

    error = expect_raises(Crig::EncodeError) do
      wire.encode(["hello"], Crig::Wire::Mode::Unary)
    end
    error.message.to_s.should contain("base64")
  end

  it "accepts the float encoding format" do
    client = Crig::Providers::OpenAI::Client.new("sk-test")

    client.config.embedding(Crig::Providers::OpenAI::TEXT_EMBEDDING_3_SMALL, 1536)
      .with_encoding_format(OpenAIEncoding::Float)
      .encode(["hello"], Crig::Wire::Mode::Unary)
      .should_not be_nil
  end
end
