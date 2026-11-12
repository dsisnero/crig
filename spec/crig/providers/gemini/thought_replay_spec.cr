require "../../../spec_helper"

# Gemini's thought-replay policy (upstream `providers/gemini/completion.rs`'s
# `ThoughtReplay`): which earlier signatures a request re-sends. It is a wire
# field that a caching transport reads to decide whether a conversation cache may
# roll, so its default and its serialized names are the contract.
describe Crig::Providers::Gemini::ThoughtReplay do
  it "replays every signature unless told otherwise" do
    default = Crig::Providers::Gemini::ThoughtReplay::All
    default.to_json.should eq(%("All"))
  end

  it "names both policies the way serde does" do
    Crig::Providers::Gemini::ThoughtReplay::All.to_json.should eq(%("All"))
    Crig::Providers::Gemini::ThoughtReplay::CurrentTurn.to_json.should eq(%("CurrentTurn"))

    Crig::Providers::Gemini::ThoughtReplay.from_json(%("All")).should eq(
      Crig::Providers::Gemini::ThoughtReplay::All
    )
    Crig::Providers::Gemini::ThoughtReplay.from_json(%("CurrentTurn")).should eq(
      Crig::Providers::Gemini::ThoughtReplay::CurrentTurn
    )
  end

  it "refuses a name it does not know" do
    expect_raises(Crig::ProviderError, /Unknown Gemini thought replay: Sometimes/) do
      Crig::Providers::Gemini::ThoughtReplay.from_json(%("Sometimes"))
    end
  end
end
