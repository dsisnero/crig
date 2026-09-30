require "../../../spec_helper"

describe "OpenRouter prompt caching" do
  it "marks the first system prompt without changing later user content" do
    body = JSON.parse(%({
      "model":"anthropic/claude-3.5-sonnet",
      "messages":[
        {"role":"system","content":"You are a helpful assistant."},
        {"role":"user","content":"Hello"}
      ]
    }))

    Crig::Providers::OpenRouter.apply_prompt_caching(body)

    system = body["messages"].as_a.first["content"].as_a.first
    system["type"].as_s.should eq("text")
    system["text"].as_s.should eq("You are a helpful assistant.")
    system["cache_control"]["type"].as_s.should eq("ephemeral")
    body["messages"].as_a[1]["content"].as_s.should eq("Hello")
  end

  it "marks only the last structured system block and leaves no-system bodies alone" do
    structured = JSON.parse(%({"messages":[{"role":"system","content":[{"type":"image","source":{"type":"url","url":"https://example.com/img.png"}},{"type":"text","text":"Describe the image."}]}]}))
    no_system = JSON.parse(%({"messages":[{"role":"user","content":"Hello"}]}))
    original = no_system.to_json

    Crig::Providers::OpenRouter.apply_prompt_caching(structured)
    Crig::Providers::OpenRouter.apply_prompt_caching(no_system)

    blocks = structured["messages"].as_a.first["content"].as_a
    blocks.first["cache_control"]?.should be_nil
    blocks.last["cache_control"]["type"].as_s.should eq("ephemeral")
    no_system.to_json.should eq(original)
  end

  it "exposes prompt caching as an immutable completion-model option" do
    model = Crig::Providers::OpenRouter::CompletionModel.new(
      Crig::Providers::OpenRouter::Client.new("dummy-key"),
      "anthropic/claude-3.5-sonnet",
    )

    cached = model.with_prompt_caching
    model.responds_to?(:prompt_caching?).should be_true
    cached.prompt_caching?.should be_true
    cached.with_strict_tools.prompt_caching?.should be_true
    cached.with_strict_tools.strict_tools?.should be_true
  end
end
