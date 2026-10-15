require "../../spec_helper"

# Ported from `model/listing/tests.rs` (upstream #2613). The `with_route` /
# `report()` route cells need the unified `ProviderError`/`ErrorReport` surface
# (Phase 4) and are still pending.
describe "Model::Model (v0.43)" do
  it "builds from id with no optional metadata" do
    model = Crig::ModelInfo.from_id("gpt-4")
    model.id.should eq("gpt-4")
    model.name.should be_nil
    model.description.should be_nil
    model.type.should be_nil
    model.created_at.should be_nil
    model.owned_by.should be_nil
    model.context_length.should be_nil
  end

  it "builds from id and name" do
    model = Crig::ModelInfo.new("gpt-4", "GPT-4")
    model.id.should eq("gpt-4")
    model.name.should eq("GPT-4")
  end

  it "uses the name for display, else the id" do
    Crig::ModelInfo.new("gpt-4", "GPT-4").display_name.should eq("GPT-4")
    Crig::ModelInfo.from_id("gpt-4").display_name.should eq("gpt-4")
  end

  it "renders its display name" do
    Crig::ModelInfo.new("gpt-4", "GPT-4").to_s.should eq("GPT-4")
  end

  it "round-trips every metadata field through JSON" do
    model = Crig::ModelInfo.new(
      "gpt-4",
      name: "GPT-4",
      description: nil,
      type: "chat",
      created_at: 1_677_610_600_i64,
      owned_by: "openai",
      context_length: 8192,
      max_output_tokens: 4096,
    )
    model.max_output_tokens.should eq(4096)

    json = model.to_json
    json.should contain("gpt-4")
    json.should contain("GPT-4")

    parsed = Crig::ModelInfo.from_json(json)
    parsed.id.should eq("gpt-4")
    parsed.name.should eq("GPT-4")
    parsed.context_length.should eq(8192)
    parsed.max_output_tokens.should eq(4096)
  end
end

describe "Model::ModelList (v0.43)" do
  it "wraps one entry" do
    Crig::ModelList.new([Crig::ModelInfo.from_id("gpt-4")]).len.should eq(1)
  end

  it "is empty for no entries" do
    list = Crig::ModelList.new([] of Crig::ModelInfo)
    list.is_empty.should be_true
    list.len.should eq(0)
  end

  it "iterates borrowed entries" do
    list = Crig::ModelList.new([
      Crig::ModelInfo.from_id("gpt-4"),
      Crig::ModelInfo.from_id("gpt-3.5-turbo"),
    ])
    list.iter.to_a.size.should eq(2)
  end

  it "iterates owned entries" do
    list = Crig::ModelList.new([
      Crig::ModelInfo.from_id("gpt-4"),
      Crig::ModelInfo.from_id("gpt-3.5-turbo"),
    ])
    list.into_iter.to_a.size.should eq(2)
  end

  it "round-trips through JSON" do
    list = Crig::ModelList.new([Crig::ModelInfo.from_id("gpt-4")])
    parsed = Crig::ModelList.from_json(list.to_json)
    parsed.len.should eq(1)
  end
end

describe "Model::ModelListingError response context (v0.43)" do
  it "previews a short body without truncation" do
    Crig::ModelListingError.format_response_body_preview(%({"ok":true}).to_slice).should eq(%({"ok":true}))
  end

  it "truncates an over-long body preview" do
    limit = Crig::ModelListingError::RESPONSE_BODY_PREVIEW_LIMIT
    body = Bytes.new(limit + 3, 0x61_u8)
    preview = Crig::ModelListingError.format_response_body_preview(body)
    preview.starts_with?("a" * limit).should be_true
    preview.ends_with?("\n...<truncated 3 bytes>").should be_true
  end

  it "names the provider, path, parse error and preview" do
    body = %({"models":[{"displayName":"broken"}]}).to_slice
    error = Crig::ModelListingError.parse_error_with_context(
      "Gemini",
      "/v1beta/models?pageSize=1000",
      "EOF while parsing an object",
      body,
    )
    error.kind.parse_error?.should be_true
    error.message.should contain("provider=Gemini")
    error.message.should contain("path=/v1beta/models?pageSize=1000")
    error.message.should contain("parse_error=EOF while parsing an object")
    error.message.should contain(%({"models":[{"displayName":"broken"}]}))
  end
end
