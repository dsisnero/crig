require "../../../spec_helper"

# The embedding wires' observation projection (upstream #2502's per-wire
# `project` functions): a reply's usage and the model it names are read before
# normalization discards them, whichever dialect's spelling carries them, and
# are scrubbed on the way through.
#
# One cell per embedding wire, because the facts share a vocabulary but not a
# position: the OpenAI family's `usage.prompt_tokens`, VoyageAI's
# `usage.total_tokens`, Cohere's `meta.billed_units`, Ollama's
# `prompt_eval_count`.
private alias EmbeddingProjection = Crig::Providers::Internal::EmbeddingProjection
private alias ObserveAttempt = Crig::Observe::AttemptObservation

private def embedding_projection_attempt : ObserveAttempt
  ObserveAttempt.new("POST", "/embeddings", [] of String)
end

private def project_embedding(payload : String) : ObserveAttempt
  attempt = embedding_projection_attempt
  EmbeddingProjection.project(payload.to_slice, attempt.sink)
  attempt
end

private def embedding_usage(attempt : ObserveAttempt) : Crig::Observe::AdapterUsage
  attempt.events.find(&.kind.usage?).not_nil!.usage.not_nil!
end

private def embedding_model(attempt : ObserveAttempt) : Crig::Observe::AdapterVerdict
  attempt.events.find(&.kind.provider?).not_nil!.verdict.not_nil!
end

describe EmbeddingProjection do
  it "projections the OpenAI family's reply" do
    attempt = project_embedding(%({
      "object":"list","model":"text-embedding-3-small",
      "usage":{"prompt_tokens":4,"total_tokens":4},
      "data":[{"object":"embedding","index":0,"embedding":[0.1]}]
    }))

    usage = embedding_usage(attempt)
    usage.input_tokens.should eq(4)
    usage.total_tokens.should eq(4)
    embedding_model(attempt).model.should eq("text-embedding-3-small")
  end

  it "projections VoyageAI's total-only reply" do
    attempt = project_embedding(%({
      "object":"list","model":"voyage-3","data":[{"embedding":[0.1],"index":0}],
      "usage":{"total_tokens":9}
    }))

    # VoyageAI reports a total and no prompt count; the total is forwarded and
    # the input stays unreported rather than guessed.
    embedding_usage(attempt).total_tokens.should eq(9)
    embedding_usage(attempt).input_tokens.should be_nil
    embedding_model(attempt).model.should eq("voyage-3")
  end

  it "projections Cohere's billed input" do
    attempt = project_embedding(%({
      "embeddings":{"float":[[0.1]]},
      "meta":{"billed_units":{"input_tokens":11}}
    }))

    embedding_usage(attempt).input_tokens.should eq(11)
    # Cohere names no model in its reply, so the verdict states none.
    attempt.events.any?(&.kind.provider?).should be_false
  end

  it "projections Ollama's eval count" do
    attempt = project_embedding(%({"embeddings":[[0.1]],"prompt_eval_count":7}))

    embedding_usage(attempt).input_tokens.should eq(7)
  end

  it "states nothing for a reply with no counters and no model" do
    attempt = project_embedding(%({"embeddings":[{"values":[0.1]}]}))

    attempt.events.any?(&.kind.usage?).should be_false
    attempt.events.any?(&.kind.provider?).should be_false
  end

  it "ignores a payload that is not JSON" do
    attempt = project_embedding("not json")

    attempt.events.empty?.should be_true
  end
end
