require "../../spec_helper"

module Crig
  describe PreparedCompletionRequest do
    it "builds with basic parameters" do
      model = FakeCompletionModel.new
      prompt = Completion::Message.user("hello")
      result = PreparedCompletionRequest(typeof(model)).build(
        model: model,
        prompt: prompt,
        chat_history: [] of Completion::Message,
        preamble: "You are helpful",
        static_context: [] of Completion::Request::Document,
        temperature: 0.7,
        max_tokens: 1024_i64,
        additional_params: nil,
        tool_choice: nil,
        tool_defs: [] of Completion::ToolDefinition,
        output_schema: nil,
        output_mode: OutputMode::Native,
        committed_output_tool: nil,
        patch: nil,
      )
      result.executable_tool_names.empty?.should be_true
      result.allowed_tool_names.empty?.should be_true
      result.output_tool_name.should be_nil
    end

    it "includes tools in executable set" do
      model = FakeCompletionModel.new
      prompt = Completion::Message.user("hello")
      tools = [
        Completion::ToolDefinition.new("tool_a", "Tool A", JSON.parse(%({"type":"object"}))),
        Completion::ToolDefinition.new("tool_b", "Tool B", JSON.parse(%({"type":"object"}))),
      ]
      result = PreparedCompletionRequest(typeof(model)).build(
        model: model, prompt: prompt,
        chat_history: [] of Completion::Message,
        preamble: nil, static_context: [] of Completion::Request::Document,
        temperature: nil, max_tokens: nil, additional_params: nil,
        tool_choice: nil, tool_defs: tools,
        output_schema: nil, output_mode: OutputMode::Native,
        committed_output_tool: nil, patch: nil,
      )
      result.executable_tool_names.should eq(Set{"tool_a", "tool_b"})
      result.allowed_tool_names.should eq(Set{"tool_a", "tool_b"})
    end

    it "generates output_tool_name in Tool mode" do
      model = FakeCompletionModel.new
      prompt = Completion::Message.user("hello")
      result = PreparedCompletionRequest(typeof(model)).build(
        model: model, prompt: prompt,
        chat_history: [] of Completion::Message,
        preamble: nil, static_context: [] of Completion::Request::Document,
        temperature: nil, max_tokens: nil, additional_params: nil,
        tool_choice: nil, tool_defs: [] of Completion::ToolDefinition,
        output_schema: JSON.parse(%({"type":"object"})),
        output_mode: OutputMode::Tool,
        committed_output_tool: nil, patch: nil,
      )
      result.output_tool_name.should eq("final_result")
    end

    it "names the output tool past a real tool that already took the name" do
      model = FakeCompletionModel.new
      tools = [
        Completion::ToolDefinition.new("final_result", "A real tool", JSON.parse(%({"type":"object"}))),
      ]
      result = PreparedCompletionRequest(typeof(model)).build(
        model: model, prompt: Completion::Message.user("hello"),
        chat_history: [] of Completion::Message,
        preamble: nil, static_context: [] of Completion::Request::Document,
        temperature: nil, max_tokens: nil, additional_params: nil,
        tool_choice: nil, tool_defs: tools,
        output_schema: JSON.parse(%({"type":"object"})),
        output_mode: OutputMode::Tool,
        committed_output_tool: nil, patch: nil,
      )

      result.output_tool_name.should eq("final_result_1")
      # The synthetic tool is advertised and allowed, but never executable.
      result.executable_tool_names.should eq(Set{"final_result"})
      result.allowed_tool_names.should eq(Set{"final_result", "final_result_1"})
      built = result.builder.build.tools.not_nil!
      output_tool = built.find { |tool| tool.name.to_s == "final_result_1" }.not_nil!
      output_tool.description.should eq(Crig::StructuredOutput::OUTPUT_TOOL_DESCRIPTION)
    end

    it "resolves a Specific choice that names the output tool to tool mode" do
      model = FakeCompletionModel.new
      result = PreparedCompletionRequest(typeof(model)).build(
        model: model, prompt: Completion::Message.user("hello"),
        chat_history: [] of Completion::Message,
        preamble: nil, static_context: [] of Completion::Request::Document,
        temperature: nil, max_tokens: nil, additional_params: nil,
        tool_choice: Completion::ToolChoice.specific(["final_result"]), tool_defs: [] of Completion::ToolDefinition,
        output_schema: JSON.parse(%({"type":"object"})),
        output_mode: OutputMode::Tool,
        committed_output_tool: nil, patch: nil,
      )

      result.output_tool_name.should eq("final_result")
      result.allowed_tool_names.should eq(Set{"final_result"})
    end

    it "rejects a real tool named like the pinned output tool" do
      model = FakeCompletionModel.new
      tools = [
        Completion::ToolDefinition.new("submit", "A real tool", JSON.parse(%({"type":"object"}))),
      ]
      error = expect_raises(Crig::ProviderError) do
        PreparedCompletionRequest(typeof(model)).build(
          model: model, prompt: Completion::Message.user("hello"),
          chat_history: [] of Completion::Message,
          preamble: nil, static_context: [] of Completion::Request::Document,
          temperature: nil, max_tokens: nil, additional_params: nil,
          tool_choice: nil, tool_defs: tools,
          output_schema: JSON.parse(%({"type":"object"})),
          output_mode: OutputMode::Tool,
          committed_output_tool: "submit", patch: nil,
        )
      end

      error.message.to_s.should contain("conflicts with the structured-output tool")
    end

    it "appends the output tool's instruction after the preamble" do
      model = FakeCompletionModel.new
      result = PreparedCompletionRequest(typeof(model)).build(
        model: model, prompt: Completion::Message.user("hello"),
        chat_history: [] of Completion::Message,
        preamble: "You answer briefly.", static_context: [] of Completion::Request::Document,
        temperature: nil, max_tokens: nil, additional_params: nil,
        tool_choice: nil, tool_defs: [] of Completion::ToolDefinition,
        output_schema: JSON.parse(%({"type":"object"})),
        output_mode: OutputMode::Tool,
        committed_output_tool: nil, patch: nil,
      )

      result.builder.preamble.should eq(
        "You answer briefly.#{Crig::StructuredOutput::AUGMENTATION_SEPARATOR}" \
        "#{Crig::StructuredOutput.output_tool_augmentation("final_result")}")
    end

    it "keeps the preamble un-augmented when the run turns augmentation off" do
      model = FakeCompletionModel.new
      result = PreparedCompletionRequest(typeof(model)).build(
        model: model, prompt: Completion::Message.user("hello"),
        chat_history: [] of Completion::Message,
        preamble: "You answer briefly.", static_context: [] of Completion::Request::Document,
        temperature: nil, max_tokens: nil, additional_params: nil,
        tool_choice: nil, tool_defs: [] of Completion::ToolDefinition,
        output_schema: JSON.parse(%({"type":"object"})),
        output_mode: OutputMode::Tool,
        committed_output_tool: nil, patch: nil,
        augment_output_preamble: false,
      )

      result.builder.preamble.should eq("You answer briefly.")
    end

    it "tells a prompted run to answer with JSON matching the canonical schema" do
      model = FakeCompletionModel.new
      schema = JSON.parse(%({"type":"object","required":["title"]}))
      result = PreparedCompletionRequest(typeof(model)).build(
        model: model, prompt: Completion::Message.user("hello"),
        chat_history: [] of Completion::Message,
        preamble: nil, static_context: [] of Completion::Request::Document,
        temperature: nil, max_tokens: nil, additional_params: nil,
        tool_choice: nil, tool_defs: [] of Completion::ToolDefinition,
        output_schema: schema,
        output_mode: OutputMode::Prompted,
        committed_output_tool: nil, patch: nil,
      )

      result.output_tool_name.should be_nil
      result.builder.preamble.should eq(Crig::StructuredOutput.prompted_augmentation(
        Crig::JSONUtils.to_canonical_string(schema)))
    end

    it "applies patch preamble override" do
      model = FakeCompletionModel.new
      prompt = Completion::Message.user("hello")
      patch = RequestPatch.new.preamble("patched preamble")
      result = PreparedCompletionRequest(typeof(model)).build(
        model: model, prompt: prompt,
        chat_history: [] of Completion::Message,
        preamble: "baseline preamble",
        static_context: [] of Completion::Request::Document,
        temperature: nil, max_tokens: nil, additional_params: nil,
        tool_choice: nil, tool_defs: [] of Completion::ToolDefinition,
        output_schema: nil, output_mode: OutputMode::Native,
        committed_output_tool: nil, patch: patch,
      )
      result.builder.preamble.should eq("patched preamble")
    end

    it "retains the patch-resolved output cap for the exact attempt" do
      model = FakeCompletionModel.new
      result = PreparedCompletionRequest(typeof(model)).build(
        model: model,
        prompt: Completion::Message.user("hello"),
        chat_history: [] of Completion::Message,
        preamble: nil,
        static_context: [] of Completion::Request::Document,
        temperature: nil,
        max_tokens: 128_i64,
        additional_params: nil,
        tool_choice: nil,
        tool_defs: [] of Completion::ToolDefinition,
        output_schema: nil,
        output_mode: OutputMode::Native,
        committed_output_tool: nil,
        patch: RequestPatch.new.max_tokens(256_u64),
      )

      result.max_tokens.should eq(256_u64)
      result.builder.build.max_tokens.should eq(256_i64)
    end

    it "applies active_tools filter from patch" do
      model = FakeCompletionModel.new
      prompt = Completion::Message.user("hello")
      tools = [
        Completion::ToolDefinition.new("tool_a", "Tool A", JSON.parse(%({"type":"object"}))),
        Completion::ToolDefinition.new("tool_b", "Tool B", JSON.parse(%({"type":"object"}))),
      ]
      patch = RequestPatch.new.active_tools(["tool_a"])
      result = PreparedCompletionRequest(typeof(model)).build(
        model: model, prompt: prompt,
        chat_history: [] of Completion::Message,
        preamble: nil, static_context: [] of Completion::Request::Document,
        temperature: nil, max_tokens: nil, additional_params: nil,
        tool_choice: nil, tool_defs: tools,
        output_schema: nil, output_mode: OutputMode::Native,
        committed_output_tool: nil, patch: patch,
      )
      result.executable_tool_names.should eq(Set{"tool_a", "tool_b"})
      result.allowed_tool_names.should eq(Set{"tool_a"})
    end
  end
end
