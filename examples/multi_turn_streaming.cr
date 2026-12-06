require "../src/crig"
require "./agent_with_default_max_turns"

module Crig::Examples::MultiTurnStreaming
  PREAMBLE = Crig::Examples::AgentWithDefaultMaxTurns::PREAMBLE
  PROMPT   = "Calculate 2 * (3 + 5) / 9  = ?. Describe the result to me."
  TOOLS    = Crig::Examples::AgentWithDefaultMaxTurns::TOOLS

  def self.build_agent(
    client : Crig::Providers::Anthropic::Client,
    model : String = Crig::Providers::Anthropic::CLAUDE_SONNET_4_6,
  ) : Crig::Agent(Crig::Providers::Anthropic::CompletionModel)
    builder = client.agent(model)
      .preamble(PREAMBLE)

    TOOLS.each do |tool|
      builder = builder.tool(tool)
    end

    builder.build
  end

  def self.run_stream(
    agent : Crig::Agent(M),
    prompt : String = PROMPT,
    max_turns : Int32 = 10,
  ) : Crig::MultiTurnStreamingResult forall M
    agent.stream_prompt(prompt).max_turns(max_turns).send_items
  end

  def self.stream_to_stdout(result : Crig::MultiTurnStreamingResult, io : IO = STDOUT) : Crig::PromptResponse
    Crig.stream_to_stdout(result, io)
  end
end
