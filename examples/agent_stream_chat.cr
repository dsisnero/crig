require "../src/crig"

module Crig::Examples::AgentStreamChat
  PREAMBLE = "You are a comedian here to entertain the user using humour and jokes."

  def self.build_agent(
    client : Crig::Providers::OpenAI::CompletionsClient,
    model : String = Crig::Providers::OpenAI::GPT_4,
  ) : Crig::Agent(Crig::Providers::OpenAI::CompletionModel)
    client.agent(model)
      .preamble(PREAMBLE)
      .build
  end

  def self.default_history : Array(Crig::Completion::Message)
    [
      Crig::Completion::Message.user("Tell me a joke!"),
      Crig::Completion::Message.assistant("Why did the chicken cross the road?\n\nTo get to the other side!"),
    ]
  end

  def self.run_stream(agent : Crig::Agent(M), prompt : String = "Entertain me!", history : Array(Crig::Completion::Message) = default_history) : Crig::MultiTurnStreamingResult forall M
    agent.stream_chat(prompt, history).send_items
  end

  def self.stream_to_stdout(result : Crig::MultiTurnStreamingResult, io : IO = STDOUT) : Crig::PromptResponse
    Crig.stream_to_stdout(result, io)
  end
end
