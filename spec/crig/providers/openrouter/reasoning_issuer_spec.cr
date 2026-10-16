require "../../../spec_helper"

# Ported from `operation/completion/tests.rs`'s
# `openrouter_reasoning_records_its_upstream_family` (upstream #2580):
# OpenRouter records the upstream family of the reasoning it relays, so Claude
# reasoning is attributed to `anthropic` and every other family to
# `openrouter/<vendor>`.
describe "OpenRouter reasoning issuer (v0.43)" do
  it "records the upstream family of decoded reasoning" do
    {
      "anthropic/claude-4.5-haiku-20251001" => "anthropic",
      "openai/gpt-5-mini"                   => "openrouter/openai",
    }.each do |model, expected|
      body = JSON.parse(<<-JSON)
        {"id":"gen-1","object":"chat.completion","created":0,"model":"#{model}",
         "choices":[{"index":0,"finish_reason":"stop","message":{"role":"assistant","content":"4",
           "reasoning_details":[{"type":"reasoning.text","text":"thinking","signature":"sig","format":"anthropic-claude-v1","index":0}]}}],
         "usage":{"prompt_tokens":1,"completion_tokens":1,"total_tokens":2}}
        JSON

      response = Crig::Providers::OpenRouter::CompletionResponse.from_json_value(body).to_completion_response
      reasoning = response.choice.select(&.kind.reasoning?).first

      reasoning.reasoning_issuer.not_nil!.name.should eq(expected)
    end
  end

  it "records the upstream family of a plain reasoning field" do
    body = JSON.parse(%({
      "id":"gen-1","object":"chat.completion","created":0,"model":"deepseek/deepseek-r1",
      "choices":[{"index":0,"finish_reason":"stop","message":{"role":"assistant","content":"4","reasoning":"thinking"}}],
      "usage":{"prompt_tokens":1,"completion_tokens":1,"total_tokens":2}
    }))

    response = Crig::Providers::OpenRouter::CompletionResponse.from_json_value(body).to_completion_response
    reasoning = response.choice.select(&.kind.reasoning?).first

    reasoning.reasoning_issuer.not_nil!.name.should eq("openrouter/deepseek")
  end
end
