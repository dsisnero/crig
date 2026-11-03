require "../../spec_helper"

# Status-based credential verification (upstream `operation/verify.rs` and
# `client/verify.rs`, #2538): the request is empty, the reply is whatever the
# endpoint answers, and the status is the verdict. A status-only decoder never
# interprets the body, so a 200 with no body at all still verifies.
private def verify_wire(dialect : Crig::Providers::OpenAI::Wire::Dialect) : Crig::Providers::OpenAI::Wire::Verify
  Crig::Providers::OpenAI::OpenAIConfig.with_key(dialect, "sk-test").verify
end

private def verify_frames(body : String) : Array(Crig::HttpClient::WireFrame)
  return [] of Crig::HttpClient::WireFrame if body.empty?

  [Crig::HttpClient::WireFrame.text(body)]
end

describe Crig::Operation::Verify do
  it "checks the dialect's credential endpoint" do
    encoded = verify_wire(Crig::Providers::OpenAI::Wire::Dialects::OPENAI)
      .encode(nil, Crig::Wire::Mode::Unary)

    encoded.request.method.should eq("GET")
    encoded.request.path.should eq("/v1/models")
    encoded.request.headers["Authorization"].should eq("Bearer sk-test")
    encoded.framing.should eq(Crig::HttpClient::Framing::Whole)
  end

  it "refuses a dialect whose credential check would cost tokens" do
    # Copilot verifies by token exchange, so its dialect states no path.
    error = expect_raises(Crig::Wire::RequestError) do
      verify_wire(Crig::Providers::OpenAI::Wire::Dialects::COPILOT)
        .encode(nil, Crig::Wire::Mode::Unary)
    end

    error.message.not_nil!.should contain("copilot offers no endpoint that checks a credential without consuming tokens")
  end

  it "accepts a body it does not interpret" do
    # Any body is fine: the status already answered the question, so the
    # decoder must not insist on a shape (an empty one included).
    ["", %({"object":"list","data":[]}), "not json at all"].each do |body|
      answer = Crig::Driver::Model.new(
        verify_wire(Crig::Providers::OpenAI::Wire::Dialects::OPENAI),
        WireSpecLocalTransport.new(verify_frames(body)),
      ).call(nil)

      answer.should eq(Crig::Operation::Verified.new)
    end
  end

  it "reports the provider it verified against" do
    verify_wire(Crig::Providers::OpenAI::Wire::Dialects::OPENAI)
      .describe.name.should eq("openai")

    verify_wire(Crig::Providers::OpenAI::Wire::Dialects::GROQ)
      .describe.name.should eq("groq")
  end
end
