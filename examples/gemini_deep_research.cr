require "../src/crig"

module Crig::Examples::GeminiDeepResearch
  DEEP_RESEARCH_AGENT     = "deep-research-pro-preview-12-2025"
  STREAM_RETRY_DELAY_SECS = 2_u64
  MODEL                   = "gemini-3-pro-preview"
  PROMPT                  = "Research the history of Google TPUs."

  struct StreamState
    property interaction_id : String?
    property last_event_id : String?
    property is_complete : Bool
    property saw_text : Bool

    def initialize(
      @interaction_id : String? = nil,
      @last_event_id : String? = nil,
      @is_complete : Bool = false,
      @saw_text : Bool = false,
    )
    end
  end

  def self.deep_research_params : JSON::Any
    JSON.parse({"agent" => DEEP_RESEARCH_AGENT, "background" => true, "store" => true,
                "agent_config" => {"type" => "deep-research", "thinking_summaries" => "auto"}}.to_json)
  end

  def self.extract_text(outputs : Array(JSON::Any)) : String
    outputs.compact_map { |content| content.as_h?.try(&.["text"]?).try(&.as_s?) if content.as_h?.try(&.["type"]?).try(&.as_s?) == "text" }.join("\n")
  end

  # Raw stream events preserve future fields while tracking the resume cursor.
  def self.handle_stream_event(state : StreamState, event : JSON::Any) : StreamState
    fields = event.as_h
    interaction = fields["interaction"]?.try(&.as_h?)
    id = interaction.try(&.["id"]?).try(&.as_s?) || state.interaction_id
    cursor = fields["event_id"]?.try(&.as_s?) || state.last_event_id
    kind = fields["event_type"]?.try(&.as_s?)
    text = fields["delta"]?.try(&.as_h?).try(&.["type"]?).try(&.as_s?) == "text"
    outputs = interaction.try(&.["steps"]?).try(&.as_a?).try do |steps|
      steps.flat_map { |step| step.as_h?.try(&.["content"]?).try(&.as_a?) || [] of JSON::Any }
    end || [] of JSON::Any
    StreamState.new(id, cursor, state.is_complete || kind == "interaction.completed", state.saw_text || text || !extract_text(outputs).empty?)
  end

  def self.build_client(api_key : String, base_url : String = Crig::Providers::Gemini::GEMINI_API_BASE_URL) : Crig::Providers::Gemini::Client
    Crig::Providers::Gemini::Client.new(api_key, base_url)
  end

  def self.build_model(
    client : Crig::Providers::Gemini::Client,
    model : String = MODEL,
  ) : Crig::Driver::Model(Crig::Providers::Gemini::Interactions::Wire::Interactions, Crig::Driver::HttpTransport(Crig::HttpClient::Native))
    client.interactions(model)
  end

  def self.build_request(prompt : String = PROMPT) : Crig::Completion::Request::CompletionRequest
    Crig::Completion::Request::CompletionRequestBuilder.new(prompt)
      .additional_params(deep_research_params)
      .build
  end
end
