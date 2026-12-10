require "../../spec_helper"

# Deterministic keyword matching (Chronicle's `Routing::KeywordMatch`): whole
# words within a bounded edit distance, so the same prompt always produces the
# same matches.
private alias Routing = Crig::Routing

describe Crig::Routing::KeywordMatch do
  it "matches whole words, so a substring does not count" do
    Routing::KeywordMatch.matches?("please review", ["review"], 0).should be_true
    Routing::KeywordMatch.matches?("preview only", ["review"], 0).should be_false
  end

  it "tolerates a typo within the stated distance" do
    Routing::KeywordMatch.matches?("please reviw", ["review"]).should be_true
    Routing::KeywordMatch.matches?("please reviw", ["review"], 0).should be_false
  end

  it "counts each keyword once, however often it appears" do
    Routing::KeywordMatch.match_count("review the review of the diff", ["review", "diff", "audit"]).should eq(2)
  end
end
