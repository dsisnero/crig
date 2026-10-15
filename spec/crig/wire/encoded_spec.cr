require "../../spec_helper"

# Ported from `wire/secret/tests.rs` (`encoded_debug_excludes_every_non_path_request_surface`)
# plus the `Body` rendering contract from `wire.rs` (upstream #2613, #2546).
describe "Wire::Encoded (v0.43)" do
  it "excludes every non-path request surface from its rendering" do
    request = HTTP::Request.new(
      "POST",
      "https://synthetic-authority.invalid/first?unknown=synthetic-query",
      HTTP::Headers{"authorization" => "synthetic-header"},
      "synthetic-body",
    )
    encoded = Crig::Wire::Encoded.new(request, Crig::HttpClient::Framing::Whole)

    [encoded.inspect, encoded.to_s].each do |rendered|
      ["synthetic-authority", "synthetic-query", "synthetic-header", "synthetic-body", "https://"].each do |marker|
        rendered.should_not contain(marker)
      end
      ["POST", "/first"].each do |useful|
        rendered.should contain(useful)
      end
    end
  end

  it "reports a body's shape and size, never its bytes" do
    body = "synthetic-body".to_slice
    Crig::Wire::Body.new(body).inspect.should eq("Bytes(#{body.size} bytes)")
    Crig::Wire::Body.multipart(Crig::HttpClient::MultipartForm.new).inspect.should eq("Multipart")
    Crig::Wire::Body.empty.inspect.should eq("Bytes(0 bytes)")
  end
end
