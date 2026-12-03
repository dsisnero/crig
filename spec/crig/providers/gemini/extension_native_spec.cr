require "../../../support/gemini_native"

private alias GE = Crig::Providers::Gemini::Extension
private alias GW = Crig::Providers::Gemini::Wire

describe "Gemini extensions on native prepared requests" do
  it "include_thoughts_joins_the_mapped_thinking_config" do
    typed = GE::GeminiOptions.new.generate_content(GE::GenerateContentOptions.new.generation_config(GE::GenerationConfig.new.include_thoughts(true)))
    request = GeminiNative.request(GeminiNative::O::GenerationOptions.new.reasoning(GeminiNative::O::Reasoning.budget(1024))).provider_option(typed)
    GeminiNative.sent(request, GeminiNative.wire("gemini-2.5-flash"))["generationConfig"]["thinkingConfig"].should eq(JSON.parse(%({"thinkingBudget":1024,"includeThoughts":true})))
  end

  it "generation_config_merges_with_the_request_fields" do
    typed = GE::GeminiOptions.new.generate_content(GE::GenerateContentOptions.new.generation_config(GE::GenerationConfig.new.top_k(40)))
    request = GeminiNative.request(temperature: 0.0).provider_option(typed)
    GeminiNative.sent(request)["generationConfig"].should eq(JSON.parse(%({"temperature":0.0,"topK":40})))
  end

  it "preserves raw cache tool and tool-config documents on the public resource builder" do
    tools = JSON.parse(%([{"functionDeclarations":[{"name":"lookup","parametersJsonSchema":{"type":"object","properties":{}}}]}])).as_a
    config = JSON.parse(%({"functionCallingConfig":{"mode":"ANY"}}))
    cache = Crig::Providers::Gemini::NewCachedContent.new(GeminiNative::MODEL).content("prefix").tools(tools).tool_config(config)
    body = cache.to_json_value
    body["tools"].should eq(JSON::Any.new(tools))
    body["toolConfig"].should eq(config)
  end

  it "keeps SDK route policy explicit without claiming a companion implementation" do
    fields = GeminiNative::O::OptionFields.new(service_tier: GeminiNative::O::ServiceTier::Default, reasoning: GeminiNative::O::Reasoning.effort(GeminiNative::O::Effort::High))
    vertex = GW::GenerateContentOptions.map(GeminiNative::MODEL, GW::GenerationRoute::Vertex, fields)
    vertex.service_tier.kind.omit?.should be_true
    vertex.reasoning.kind.send?.should be_true
    grpc = GW::GenerateContentOptions.map(GeminiNative::MODEL, GW::GenerationRoute::Grpc, fields)
    grpc.reasoning.kind.unsupported?.should be_true
    grpc.service_tier.kind.unsupported?.should be_true
  end
end
