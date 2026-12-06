require "../src/crig"

module Crig::Examples::AnthropicStreaming
  PREAMBLE = "Be precise and concise."
  PROMPT   = "When and where and what type is the next solar eclipse?"

  def self.build_agent(
    client : Crig::Providers::Anthropic::Client,
    model : String = Crig::Providers::Anthropic::CLAUDE_SONNET_4_6,
  )
    client.agent(model)
      .preamble(PREAMBLE)
      .temperature(0.5)
      .build
  end

  def self.run_stream(agent : Crig::Agent(M), prompt : String = PROMPT) : Crig::MultiTurnStreamingResult forall M
    agent.stream_prompt(prompt).send_items
  end

  def self.stream_to_stdout(result : Crig::MultiTurnStreamingResult, io : IO = STDOUT) : Crig::PromptResponse
    Crig.stream_to_stdout(result, io)
  end
end
