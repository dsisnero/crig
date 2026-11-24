require "../../spec_helper"

# Ported from `operation/completion/tests.rs` (upstream v0.44.0): a completion's
# usage carries its cost — the one the provider reported, else the counters
# priced at the catalog's prices for the requested model. A model the catalog
# does not price, a reply that omits a counter, and a provider the catalog does
# not bill at API rates have no cost; none is made up.
private alias PricedUsage = Crig::Completion::Usage
private alias PricedCost = Crig::Completion::Cost

private def priced_tokens(input : Int64, output : Int64) : PricedUsage
  PricedUsage.new(input_tokens: input, output_tokens: output)
end

private def priced_response(provider : String, model : String, usage : PricedUsage) : Crig::Completion::CompletionResponse(JSON::Any)
  Crig::Operation::Turn.new(provider, model: model).finish(
    Crig::Operation::Finish.new(usage: usage),
    Crig::Wire::Reply.new(provider: provider),
  )
end

private def priced_close(left : Float64?, right : Float64) : Bool
  left.try { |value| (value - right).abs <= 1e-12 } || false
end

describe "a completion's catalog-priced cost" do
  it "keeps a cost the provider reported" do
    usage = priced_tokens(1_000, 100).cost(PricedCost.from_total(0.5))

    response = priced_response("anthropic", "claude-sonnet-4-6", usage)

    cost = response.usage.cost.not_nil!
    cost.total.should eq(0.5)
    cost.input.should be_nil
    cost.output.should be_nil
  end

  it "prices an unreported cost at the catalog's prices" do
    # Claude Sonnet 4.6: 3, 15, 0.3 and 3.75 USD per million tokens.
    usage = PricedUsage.new(
      input_tokens: 1_000_000_i64,
      output_tokens: 100_000_i64,
      cached_input_tokens: 200_000_i64,
      cache_creation_input_tokens: 100_000_i64,
    )

    response = priced_response("anthropic", "claude-sonnet-4-6", usage)

    cost = response.usage.cost.not_nil!
    # Uncached input: 1,000,000 - 200,000 - 100,000 tokens, at the input price.
    priced_close(cost.input, 2.1).should be_true
    priced_close(cost.output, 1.5).should be_true
    priced_close(cost.cache_read, 0.06).should be_true
    priced_close(cost.cache_write, 0.375).should be_true
    priced_close(cost.total, 4.035).should be_true
    # Pricing never touches the counters.
    response.usage.input_tokens.should eq(1_000_000)

    # A dated snapshot of a listed model has its price, and a cache rate the row
    # does not list is charged at the input price.
    snapshot = priced_response("anthropic", "claude-sonnet-4-6-20260101", priced_tokens(1_000_000, 0))
    priced_close(snapshot.usage.cost.not_nil!.input, 3.0).should be_true

    deepseek = priced_response(
      "deepseek", "deepseek-v4-flash",
      PricedUsage.new(input_tokens: 1_000_000_i64, output_tokens: 0_i64, cached_input_tokens: 1_000_000_i64),
    )
    priced_close(deepseek.usage.cost.not_nil!.cache_read, 0.003).should be_true

    written = priced_response(
      "deepseek", "deepseek-v4-flash",
      PricedUsage.new(
        input_tokens: 1_000_000_i64, output_tokens: 0_i64, cache_creation_input_tokens: 1_000_000_i64,
      ),
    )
    priced_close(written.usage.cost.not_nil!.cache_write, 0.15).should be_true
  end

  it "makes no cost up without a price or the counters" do
    {
      {"anthropic", "not-in-the-catalog", priced_tokens(10, 10)},
      {"test", "claude-sonnet-4-6", priced_tokens(10, 10)},
      {"anthropic", "claude-sonnet-4-6", PricedUsage.new},
      {"anthropic", "claude-sonnet-4-6", PricedUsage.new(input_tokens: 10_i64)},
      {"anthropic", "claude-sonnet-4-6", PricedUsage.new(output_tokens: 10_i64)},
    }.each do |(provider, model, usage)|
      priced_response(provider, model, usage).usage.cost.should be_nil
    end
  end

  it "prices no subscription or local provider at the catalog's API rates" do
    # The catalog prices Copilot's API rate; the reply is still not billed at it.
    Crig::Catalog::Catalog.lookup("copilot", "gpt-5.3-codex").not_nil!.pricing.should_not be_nil
    # OLLAMA: the catalog has no table under this vendor until Phase 11's
    # read-through, so its replies are unpriced twice over. Upstream's cell also
    # asserts the catalog prices `ollama/gpt-oss:20b`; that half flips with
    # `spec/crig/catalog/models_json_spec.cr`.
    Crig::Catalog::Catalog.lookup("ollama", "gpt-oss:20b").should be_nil

    {"copilot" => "gpt-5.3-codex", "ollama" => "gpt-oss:20b", "chatgpt" => "gpt-5.3-codex"}.each do |provider, model|
      response = priced_response(provider, model, priced_tokens(1_000_000, 100_000))
      response.usage.cost.should be_nil

      # A cost they report themselves is kept.
      reported = priced_tokens(10, 10).cost(PricedCost.from_total(0.5))
      priced_response(provider, model, reported).usage.cost.should eq(PricedCost.from_total(0.5))
    end
  end
end
