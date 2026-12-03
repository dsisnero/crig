require "../../../support/anthropic_native"

private alias AE = Crig::Providers::Anthropic

describe "Anthropic extensions through prepared Messages" do
  it "task_budget_merges_into_output_config" do
    request = AnthropicNative.request(Crig::Completion::Options::GenerationOptions.new.reasoning(Crig::Completion::Options::Effort::High), schema: AnthropicNative.schema)
      .provider_option(AE::AnthropicOptions.new.task_budget(AE::TaskBudget.new(20_000).remaining(5_000)))
    config = AnthropicNative.sent(request, AnthropicNative.wire("claude-opus-4-8"))["output_config"]
    config["effort"].as_s.should eq("high")
    config["format"].as_h?.should_not be_nil
    config["task_budget"].should eq(JSON.parse(%({"type":"tokens","total":20000,"remaining":5000})))
    request = AnthropicNative.request.provider_option(AE::AnthropicOptions.new.task_budget(AE::TaskBudget.new(64_000)))
    AnthropicNative.sent(request)["output_config"].should eq(JSON.parse(%({"task_budget":{"type":"tokens","total":64000}})))
  end

  it "a_typed_container_replaces_the_history_container" do
    response = AnthropicNative.decode([JSON.parse(%({"type":"text","text":"ok"}))], extras: JSON.parse(%({"container":{"id":"c-hist"}})))
    request = AnthropicNative::C::Request::CompletionRequest.new(chat_history: [AnthropicNative::C::Message.user("q"), response.message.not_nil!, AnthropicNative::C::Message.user("next")])
    AnthropicNative.sent(request)["container"].as_s.should eq("c-hist")
    typed = request.provider_option(AE::AnthropicOptions.new.container("c-typed"))
    AnthropicNative.sent(typed)["container"].as_s.should eq("c-typed")
    skills = AE::ContainerParam.skills([AE::Skill.new(AE::SkillKind::Anthropic, "xlsx"), AE::Skill.new(AE::SkillKind::Custom, "skill_abc123").version("latest")])
    typed = request.provider_option(AE::AnthropicOptions.new.container(skills))
    AnthropicNative.sent(typed)["container"].should eq(JSON.parse(%({"skills":[{"type":"anthropic","skill_id":"xlsx"},{"type":"custom","skill_id":"skill_abc123","version":"latest"}]})))
  end
end
