require "../src/crig"

module Crig::Examples::GeminiStreaming
  PREAMBLE = "Be precise and concise."
  PROMPT   = "When and where and what type is the next solar eclipse?"

  def self.generation_config : JSON::Any
    JSON.parse(%({"thinkingConfig":{"includeThoughts":true,"thinkingBudget":2048}}))
  end

  def self.additional_params(
    config : JSON::Any = generation_config,
  ) : JSON::Any
    JSON.parse(%({"generationConfig":#{config.to_json}}))
  end

  def self.build_agent(
    client : Crig::Providers::Gemini::Client,
    model : String = Crig::Providers::Gemini::GEMINI_2_5_FLASH,
    config : JSON::Any = generation_config,
  )
    client.agent(model)
      .preamble(PREAMBLE)
      .temperature(0.5)
      .additional_params(additional_params(config))
      .build
  end

  def self.run_stream(agent : Crig::Agent(M), prompt : String = PROMPT) : Crig::StreamingCompletionResponse(Crig::PromptResponse) forall M
    agent.stream_prompt(prompt).send
  end

  def self.stream_to_stdout(stream : Crig::StreamingCompletionResponse(Crig::PromptResponse), io : IO = STDOUT) : Crig::PromptResponse
    Crig.stream_to_stdout(stream, io)
  end
end
