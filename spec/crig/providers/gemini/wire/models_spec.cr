require "../../../../spec_helper"

# Gemini's model-listing wires (upstream `providers/gemini/model_listing.rs`,
# #2538, #2582): `GET /v1beta/models` paged on `nextPageToken`, with the
# credential in the query for the GenerateContent family and in an
# `x-goog-api-key` header for the Interactions family — the same route, two
# credential placements. A page's models keep the order the provider listed
# them, and an empty cursor is dropped rather than re-sent.
private alias ModelsWire = Crig::Providers::Gemini::Wire::Models
private alias InteractionsModelsWire = Crig::Providers::Gemini::Wire::InteractionsModels
private alias ModelsDecoder = Crig::Providers::Gemini::Wire::ModelsDecoder

private def models_wire : ModelsWire
  ModelsWire.new(Crig::Providers::Gemini::GeminiConfig.new("gemini-test-key"))
end

private def interactions_models_wire : InteractionsModelsWire
  InteractionsModelsWire.new(Crig::Providers::Gemini::GeminiConfig.new("gemini-test-key"))
end

private def models_page_body(next_token : String? = nil) : String
  models = [
    %({"name":"models/gemini-2.5-flash","displayName":"Gemini 2.5 Flash","description":"fast",) +
    %("inputTokenLimit":1048576,"outputTokenLimit":8192}),
    %({"name":"models/gemini-2.5-pro","displayName":"Gemini 2.5 Pro","inputTokenLimit":2097152}),
  ]
  token = next_token ? %(,"nextPageToken":"#{next_token}") : ""
  %({"models":[#{models.join(",")}]#{token}})
end

describe Crig::Providers::Gemini::Wire::Models do
  it "sends the credential as the last query pair" do
    encoded = models_wire.encode(nil, Crig::Wire::Mode::Unary)
    target = encoded.request.resource

    target.starts_with?("/v1beta/models?").should be_true
    target.should contain("pageSize=1000")
    # The key rides last, after the page-size parameter the route always sends.
    target.ends_with?("&key=gemini-test-key").should be_true
    encoded.framing.should eq(Crig::HttpClient::Framing::Whole)
    encoded.route.should eq("/v1beta/models")
  end

  it "carries the page cursor when one is given" do
    encoded = models_wire.encode("page-2", Crig::Wire::Mode::Unary)

    encoded.request.resource.should contain("pageToken=page-2")
    encoded.request.resource.ends_with?("&key=gemini-test-key").should be_true
  end

  it "sends the Interactions family's credential as a header only" do
    encoded = interactions_models_wire.encode(nil, Crig::Wire::Mode::Unary)

    encoded.request.resource.should eq("/v1beta/models?pageSize=1000")
    encoded.request.headers["x-goog-api-key"].should eq("gemini-test-key")
    # No key anywhere in the target: that family's log never states it.
    encoded.request.resource.should_not contain("key=")
  end

  it "folds a page in order and names the next cursor" do
    page = ModelsDecoder.new.decode_page(models_page_body("page-2"))

    page.models.map(&.id).should eq(["gemini-2.5-flash", "gemini-2.5-pro"])
    page.models.first.name.should eq("Gemini 2.5 Flash")
    page.models.first.description.should eq("fast")
    page.models.first.context_length.should eq(1_048_576)
    page.models.first.max_output_tokens.should eq(8_192)
    page.next.should eq("page-2")
  end

  it "drops an empty cursor rather than re-sending it" do
    ModelsDecoder.new.decode_page(models_page_body("")).next.should be_nil
    ModelsDecoder.new.decode_page(%({"models":[]})).next.should be_nil
  end

  it "stores as its configuration alone" do
    stored = JSON.parse(models_wire.to_json)
    stored.as_h.keys.should eq(["provider"])
    stored["provider"]["api_key"].as_s.should eq("[redacted]")

    restored = ModelsWire.from_json(models_wire.to_json)
    restored.provider.api_key.empty?.should be_true
  end
end
