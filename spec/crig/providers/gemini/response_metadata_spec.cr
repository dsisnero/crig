require "../../../spec_helper"

describe "Gemini response metadata" do
  it "deserializes omitted repeated proto3 response fields" do
    Crig::Providers::Gemini::CitationMetadata.from_json(%({})).citation_sources.should be_empty

    logprobs = Crig::Providers::Gemini::LogprobsResult.from_json(%({}))
    logprobs.top_candidates.should be_empty
    logprobs.log_probability_sum.should be_nil
    logprobs.chosen_candidates.should be_empty

    Crig::Providers::Gemini::TopCandidate.from_json(%({})).candidates.should be_empty
  end

  it "deserializes Gemini's documented logprobs JSON field names" do
    logprobs = Crig::Providers::Gemini::LogprobsResult.from_json(%({
      "topCandidates":[{"candidates":[
        {"token":"Hello","tokenId":123,"logProbability":-0.1},
        {"token":"Hi","tokenId":124,"logProbability":-1.25}
      ]}],"logProbabilitySum":-0.1,"chosenCandidates":[
        {"token":"Hello","tokenId":123,"logProbability":-0.1}
      ]
    }))

    logprobs.top_candidates.size.should eq(1)
    logprobs.top_candidates.first.candidates.size.should eq(2)
    first = logprobs.top_candidates.first.candidates.first
    first.token.should eq("Hello")
    first.token_id.should eq(123)
    first.log_probability.should eq(-0.1)
    logprobs.log_probability_sum.should eq(-0.1)
    logprobs.chosen_candidates.first.token.should eq("Hello")
    logprobs.chosen_candidates.first.token_id.should eq(123)
    logprobs.chosen_candidates.first.log_probability.should eq(-0.1)
  end
end
