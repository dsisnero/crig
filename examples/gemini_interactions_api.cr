require "../src/crig"

module Crig::Examples::GeminiInteractionsAPI
  BASIC_MODEL   = "gemini-3-flash-preview"
  BASIC_PROMPT  = "Give me two fun facts about hummingbirds."
  FOLLOW_PROMPT = "Now answer with a short analogy."
  SEARCH_PROMPT = "Who won the Euro 2024 tournament?"
  URL_1         = "https://www.rust-lang.org/"
  URL_2         = "https://doc.rust-lang.org/book/"
  URL_PROMPT    = "Compare the focus of the pages at #{URL_1} and #{URL_2}. Provide a concise summary."
  CODE_PROMPT   = "What is the sum of the first 50 prime numbers? Use code execution to compute it."
  TOOL_PROMPT   = "Use the add tool to sum 7 and 11."

  def self.build_client(api_key : String, base_url : String = Crig::Providers::Gemini::GEMINI_API_BASE_URL) : Crig::Providers::Gemini::Client
    Crig::Providers::Gemini::Client.new(api_key, base_url)
  end

  # The Interactions API model for `model` (upstream `Gemini::interactions`):
  # the wire on the client's transport, driven by `#call` or `#stream`.
  def self.build_model(
    client : Crig::Providers::Gemini::Client,
    model : String = BASIC_MODEL,
  ) : Crig::Driver::Model(Crig::Providers::Gemini::Interactions::Wire::Interactions, Crig::Driver::HttpTransport(Crig::HttpClient::Native))
    client.interactions(model)
  end

  def self.extract_text(choice : Crig::OneOrMany(Crig::Completion::AssistantContent)) : String
    choice.to_a.compact_map(&.text.try(&.text)).join
  end

  def self.first_tool_call(choice : Crig::OneOrMany(Crig::Completion::AssistantContent)) : Crig::Completion::ToolCall?
    choice.to_a.find(&.kind.tool_call?).try(&.tool_call)
  end

  def self.basic_request : Crig::Completion::Request::CompletionRequest
    params = JSON.parse(%({"store":true}))
    Crig::Completion::Request::CompletionRequestBuilder.new(BASIC_PROMPT)
      .preamble("Be concise.")
      .additional_params(params)
      .build
  end

  def self.follow_request(interaction_id : String) : Crig::Completion::Request::CompletionRequest
    params = JSON.parse({"previous_interaction_id" => interaction_id}.to_json)
    Crig::Completion::Request::CompletionRequestBuilder.new(FOLLOW_PROMPT)
      .additional_params(params)
      .build
  end

  def self.search_request : Crig::Completion::Request::CompletionRequest
    params = JSON.parse(%({"tools":[{"type":"google_search"}]}))
    Crig::Completion::Request::CompletionRequestBuilder.new(SEARCH_PROMPT)
      .additional_params(params)
      .build
  end

  def self.url_request : Crig::Completion::Request::CompletionRequest
    params = JSON.parse(%({"tools":[{"type":"url_context"}]}))
    Crig::Completion::Request::CompletionRequestBuilder.new(URL_PROMPT)
      .additional_params(params)
      .build
  end

  def self.code_request : Crig::Completion::Request::CompletionRequest
    params = JSON.parse(%({"tools":[{"type":"code_execution"}]}))
    Crig::Completion::Request::CompletionRequestBuilder.new(CODE_PROMPT)
      .additional_params(params)
      .build
  end

  def self.add_tool : Crig::Completion::ToolDefinition
    Crig::Completion::ToolDefinition.new(
      "add",
      "Add two numbers together",
      JSON.parse(%({
        "type":"object",
        "properties":{"x":{"type":"number"},"y":{"type":"number"}},
        "required":["x","y"]
      }))
    )
  end

  def self.tool_request : Crig::Completion::Request::CompletionRequest
    params = JSON.parse(%({"store":true}))
    Crig::Completion::Request::CompletionRequestBuilder.new(TOOL_PROMPT)
      .tool(add_tool)
      .tool_choice(Crig::Completion::ToolChoice.required)
      .additional_params(params)
      .build
  end
end
