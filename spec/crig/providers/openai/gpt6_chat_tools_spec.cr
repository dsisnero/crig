require "../../../spec_helper"

module Crig::Providers::OpenAI
  describe "GPT-6 Chat Completions tool routing (upstream #2632)" do
    it "exposes the GPT-6 and GPT-5.4 model constants" do
      GPT_6_ASTRA.should eq("gpt-6-astra")
      GPT_6_1_SOL.should eq("gpt-6.1-sol")
      GPT_6_SOL.should eq("gpt-6-sol")
      GPT_6_LUNA.should eq("gpt-6-luna")
      GPT_5_4.should eq("gpt-5.4")
      GPT_5_4_MINI.should eq("gpt-5.4-mini")
      GPT_5_4_NANO.should eq("gpt-5.4-nano")
      GPT_5_2_PRO.should eq("gpt-5.2-pro")
    end

    it "advertises the tools the caller declared on every GPT-6 model" do
      # The retired typed builder refused these models (upstream #2632 was a
      # guard on that surface). The configured native wire advertises what the
      # caller declares, without a model-name guard — the vendor API is the
      # contract, and a provider that cannot take the request answers it.
      [GPT_6_ASTRA, GPT_6_1_SOL, GPT_6_SOL, GPT_6_LUNA].each do |model|
        request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hi")
          .tool(Crig::Completion::ToolDefinition.new("probe", "probe", JSON.parse(%({"type":"object"}))))
          .build
        body = openai_chat_body(model, request)
        body["tools"].as_a.first["function"]["name"].as_s.should eq("probe")
        body["tool_choice"]?.should be_nil
      end
    end

    it "builds the Chat body with the tools the caller declared" do
      request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hi")
        .tool(Crig::Completion::ToolDefinition.new("probe", "probe", JSON.parse(%({"type":"object"}))))
        .build
      body = openai_chat_body(GPT_6_ASTRA, request)
      body["tools"].as_a.first["function"]["name"].as_s.should eq("probe")
    end
  end
end
