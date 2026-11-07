require "../../spec_helper"

# The observation boundary a failure is filed under (upstream
# `observe::adapter::AdapterErrorBoundary`, #2502/#2582): a typed transport
# failure and the unified error both name where an attempt failed, so an
# adapter never infers it from a message.
private alias JevBoundary = Crig::Observe::AdapterErrorBoundary
private alias JevHttpError = Crig::HttpClient::Error

private def adapter_boundary_from(kind : JevHttpError::Kind) : JevBoundary
  JevBoundary.from_http(JevHttpError.new(kind, "typed"))
end

describe Crig::Observe::AdapterErrorBoundary do
  it "classifies a typed transport failure by its HTTP kind" do
    {
      JevHttpError::Kind::Protocol                     => JevBoundary::Request,
      JevHttpError::Kind::InvalidHeaderValue           => JevBoundary::Request,
      JevHttpError::Kind::NoHeaders                    => JevBoundary::Request,
      JevHttpError::Kind::InvalidContentType           => JevBoundary::Decode,
      JevHttpError::Kind::StreamEnded                  => JevBoundary::Transport,
      JevHttpError::Kind::InvalidStatusCode            => JevBoundary::ProviderResponse,
      JevHttpError::Kind::InvalidStatusCodeWithMessage => JevBoundary::ProviderResponse,
      JevHttpError::Kind::Instance                     => JevBoundary::Unknown,
    }.each do |kind, boundary|
      adapter_boundary_from(kind).should eq(boundary), kind.to_s
    end
  end

  it "spells each boundary as its snake-case wire code" do
    {
      JevBoundary::Request          => "request",
      JevBoundary::ProviderResponse => "provider_response",
      JevBoundary::Decode           => "decode",
      JevBoundary::Transport        => "transport",
      JevBoundary::Unknown          => "unknown",
    }.each do |boundary, code|
      boundary.as_str.should eq(code)
    end
  end
end
