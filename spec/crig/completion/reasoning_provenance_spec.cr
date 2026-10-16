require "../../spec_helper"

# Ported from `completion/message/identity.rs` (`Issuer`, `Sealed<Reasoning>`)
# and `operation/completion/tests.rs::sealed_reasoning_round_trips_and_older_histories_do_not_load`
# (upstream #2578, #2580).
describe "Completion reasoning provenance (v0.43)" do
  describe "Issuer" do
    it "accepts the same issuer exactly" do
      Crig::Completion::Issuer.new("anthropic").accepts(
        Crig::Completion::Issuer.new("anthropic")
      ).should be_true
    end

    it "rejects a different issuer" do
      Crig::Completion::Issuer.new("anthropic").accepts(
        Crig::Completion::Issuer.new("openai")
      ).should be_false
    end

    it "accepts every issuer under a family name ending in `/`" do
      family = Crig::Completion::Issuer.new("openrouter/")
      family.accepts(Crig::Completion::Issuer.new("openrouter/openai")).should be_true
      family.accepts(Crig::Completion::Issuer.new("openrouter/google")).should be_true
    end

    it "does not accept a bare gateway through its family name alone" do
      Crig::Completion::Issuer.new("openrouter/").accepts(
        Crig::Completion::Issuer.new("openrouter")
      ).should be_false
    end

    it "round-trips as a transparent string" do
      issuer = Crig::Completion::Issuer.new("openrouter/anthropic")
      issuer.to_json.should eq(%("openrouter/anthropic"))
      Crig::Completion::Issuer.from_json(issuer.to_json).should eq(issuer)
    end
  end

  describe "Sealed reasoning" do
    it "round-trips and refuses older histories without an issuer" do
      signed = Crig::Completion::Reasoning.new_with_signature("thought", "sig")
        .sealed("anthropic")

      json = signed.to_json
      JSON.parse(json)["issuer"].as_s.should eq("anthropic")

      back = Crig::Completion::SealedReasoning.from_json(json)
      back.should eq(signed)
      back.open(Crig::Completion::Issuer.new("anthropic")).should_not be_nil
      back.open(Crig::Completion::Issuer.new("gcp.gemini")).should be_nil

      # Reasoning persisted before it was sealed names a `provider`, or no
      # issuer at all: it does not load.
      legacy = JSON.parse(json).as_h
      legacy.delete("issuer")
      expect_raises(Crig::Completion::MessageError) do
        Crig::Completion::SealedReasoning.from_json(legacy.to_json)
      end
      legacy["provider"] = JSON::Any.new("anthropic")
      expect_raises(Crig::Completion::MessageError) do
        Crig::Completion::SealedReasoning.from_json(legacy.to_json)
      end
    end

    it "opens for any accepting issuer in a set" do
      sealed = Crig::Completion::Reasoning.new("thinking").sealed("openrouter/openai")
      issuers = [
        Crig::Completion::Issuer.new("anthropic"),
        Crig::Completion::Issuer.new("openrouter/"),
      ]
      sealed.open_for(issuers).should_not be_nil
      sealed.open_for([Crig::Completion::Issuer.new("anthropic")]).should be_nil
    end
  end
end
