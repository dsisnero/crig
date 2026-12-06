require "../spec_helper"

# A failure to build a provider request (ported from `error/encode_tests.rs`,
# upstream #2586): `EncodeError` converts only into a request failure, so every
# provider classifies its encode failures alike — a refused tool choice, a
# content type it cannot carry, an unsupported parameter, or a dialect that
# offers no endpoint are all the same failure to a caller.
describe Crig::EncodeError do
  it "converts only into a request failure" do
    error = Crig::EncodeError.request("bad name")

    # Upstream's `#[error(transparent)]`: the encode failure says what the
    # request failure says.
    error.message.should eq("RequestError: bad name")

    provider_error = error.into_provider_error
    provider_error.kind.should eq(Crig::ErrorKind::Request)
    provider_error.message.should eq("RequestError: bad name")
    provider_error.retryable?.should be_false
    provider_error.report.kind.should eq(Crig::ErrorKind::Request)
  end

  # upstream `an_unsupported_option_is_read_back_from_the_encode_error`
  it "reads a refused option back from the encode error" do
    refusal = Crig::Completion::Options::UnsupportedOption.new(
      "cache", "deepseek", "deepseek-v4", "no cache",
    )
    error = Crig::EncodeError.unsupported(refusal)

    error.unsupported_option.should eq(refusal)
    Crig::EncodeError.request("other").unsupported_option.should be_nil

    provider_error = error.into_provider_error
    provider_error.kind.should eq(Crig::ErrorKind::Request)
    provider_error.unsupported_option.should eq(refusal)
    provider_error.message.should eq(
      "RequestError: `cache` is not supported by deepseek model `deepseek-v4`: no cache",
    )
  end

  it "keeps the reason it wrapped" do
    inner = Exception.new("document")
    provider_error = Crig::EncodeError.request(Exception.new("backend failed", cause: inner))
      .into_provider_error

    provider_error.kind.should eq(Crig::ErrorKind::Request)
    provider_error.message.should eq("RequestError: backend failed")
    provider_error.report.source_chain.should eq(["backend failed", "document"])
  end
end
