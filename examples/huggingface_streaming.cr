require "../src/crig"

module Crig::Examples::HuggingFaceStreaming
  PREAMBLE       = "Be precise and concise."
  PROMPT         = "When and where and what type is the next solar eclipse?"
  HF_MODEL       = "meta-llama/Meta-Llama-3.1-8B-Instruct"
  TOGETHER_MODEL = "deepseek-ai/DeepSeek-R1"

  def self.build_hf_agent(
    client : Crig::Providers::OpenAI::CompletionsClient,
    model : String = HF_MODEL,
  )
    client.agent(model)
      .preamble(PREAMBLE)
      .temperature(0.5)
      .build
  end

  def self.build_together_client(api_key : String) : Crig::Providers::OpenAI::CompletionsClient
    Crig::Providers::HuggingFace.new(api_key).config.with_sub_route(Crig::Providers::OpenAI::Wire::SubRoute.together).client
  end

  def self.build_together_agent(
    client : Crig::Providers::OpenAI::CompletionsClient,
    model : String = TOGETHER_MODEL,
  )
    client.agent(model)
      .preamble(PREAMBLE)
      .temperature(0.5)
      .build
  end

  def self.run_stream(agent : Crig::Agent(M), prompt : String = PROMPT) : Crig::StreamingCompletionResponse(Crig::PromptResponse) forall M
    agent.stream_prompt(prompt).send
  end

  def self.stream_to_stdout(stream : Crig::StreamingCompletionResponse(Crig::PromptResponse), io : IO = STDOUT) : Crig::PromptResponse
    Crig.stream_to_stdout(stream, io)
  end
end
