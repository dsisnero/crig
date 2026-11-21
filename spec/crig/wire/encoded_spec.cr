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

  # Upstream `wire/secret/tests.rs::gemini_encoded_debug_redacts_query_without_removing_authentication`,
  # over the Gemini wire that exists in the port (its embedding wire, which
  # authenticates the same way the generate-content family does: `?key=`).
  it "redacts a query credential without removing the method or the path" do
    key = "synthetic-gemini-query-key"
    wire = Crig::Providers::Gemini::GeminiConfig.new(key)
      .embedding(Crig::Providers::Gemini::EMBEDDING_001, nil)
    encoded = wire.encode(["hello"], Crig::Wire::Mode::Unary)

    # The credential is on the request, where the transport sends it.
    encoded.request.query_params["key"].should eq(key)

    [encoded.inspect, encoded.to_s].each do |rendered|
      rendered.should_not contain(key)
      rendered.should contain("POST")
      rendered.should contain("/v1beta/models/gemini-embedding-001:batchEmbedContents")
    end
  end

  it "reports a body's shape and size, never its bytes" do
    body = "synthetic-body".to_slice
    Crig::Wire::Body.new(body).inspect.should eq("Bytes(#{body.size} bytes)")
    Crig::Wire::Body.multipart(Crig::HttpClient::MultipartForm.new).inspect.should eq("Multipart")
    Crig::Wire::Body.empty.inspect.should eq("Bytes(0 bytes)")
  end
end
