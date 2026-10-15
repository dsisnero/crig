require "../../spec_helper"

# Ported from `wire/secret/tests.rs` (upstream #2613, #2546). The provider
# config round-trip legs need the `Wire`/`Encoded` encode layer and are still
# pending; these are `Secret`'s own tests.
describe "Wire::Secret (v0.43)" do
  it "never renders or serializes its value" do
    secret = Crig::Wire::Secret.from("sk-live-do-not-print")
    secret.inspect.should eq("[redacted]")
    secret.to_json.should eq(%("[redacted]"))
    secret.expose.should eq("sk-live-do-not-print")
  end

  it "compares by value" do
    Crig::Wire::Secret.from("k").should eq(Crig::Wire::Secret.from("k"))
    Crig::Wire::Secret.from("k").should_not eq(Crig::Wire::Secret.from("j"))
  end

  it "deserializes from a bare string" do
    Crig::Wire::Secret.from_json(%("k")).expose.should eq("k")
  end

  it "reloads the redaction sentinel as no credential" do
    stored = Crig::Wire::Secret.from("sk-live-do-not-print").to_json
    reloaded = Crig::Wire::Secret.from_json(stored)
    reloaded.empty?.should be_true
    reloaded.should eq(Crig::Wire::Secret.new)
  end
end
