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

    it "refuses tools on the Chat wire for models that never take them" do
      [GPT_6_ASTRA, GPT_6_1_SOL].each do |model|
        error = expect_raises(Crig::EncodeError) do
          OpenAI.refuse_tools_on_reasoning_chat!(model, ["probe"], nil)
        end

        message = error.message.not_nil!
        message.should contain("#{model} cannot call function tools on Chat Completions")
        message.should contain("Use the Responses wire")
      end
    end

    it "refuses tools on gpt-6-sol and gpt-6-luna without reasoning_effort none" do
      [GPT_6_SOL, GPT_6_LUNA].each do |model|
        error = expect_raises(Crig::EncodeError) do
          OpenAI.refuse_tools_on_reasoning_chat!(model, ["probe"], nil)
        end

        error.message.not_nil!.should contain("only at reasoning_effort \"none\"")
      end
    end

    it "allows gpt-6-sol tools at reasoning_effort none" do
      OpenAI.refuse_tools_on_reasoning_chat!(
        GPT_6_SOL,
        ["probe"],
        JSON.parse(%({"reasoning_effort":"none"}))
      )
    end

    it "does not refuse other models or tool-free requests" do
      OpenAI.refuse_tools_on_reasoning_chat!("gpt-4o", ["probe"], nil)
      OpenAI.refuse_tools_on_reasoning_chat!(GPT_6_ASTRA, [] of String, nil)
    end

    it "builds the Chat body with the tools the caller declared" do
      # The configured Chat wire advertises what the caller declares; the
      # refusal above is the legacy typed builder's, not the wire's.
      request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hi")
        .tool(Crig::Completion::ToolDefinition.new("probe", "probe", JSON.parse(%({"type":"object"}))))
        .build
      body = openai_chat_body(GPT_6_ASTRA, request)
      body["tools"].as_a.first["function"]["name"].as_s.should eq("probe")
    end
  end
end
