require "../../../support/anthropic_native"

describe "native Messages finish reasons" do
  it "maps stop sequences and refusals through the driver" do
    AnthropicNative.decode([] of JSON::Any, "stop_sequence").finish_reason.not_nil!.kind.stop?.should be_true
    AnthropicNative.decode([] of JSON::Any, "refusal").finish_reason.not_nil!.kind.content_filter?.should be_true
  end
end
