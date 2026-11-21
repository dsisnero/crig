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

  def self.deep_research_params : Crig::Providers::Gemini::Interactions::AdditionalParameters
    Crig::Providers::Gemini::Interactions::AdditionalParameters.new(
      agent: DEEP_RESEARCH_AGENT,
      background: true,
      store: true,
      agent_config: Crig::Providers::Gemini::Interactions::AgentConfig.deep_research(
        thinking_summaries: Crig::Providers::Gemini::Interactions::ThinkingSummaries::Auto
      )
    )
  end

  def self.extract_text(outputs : Array(Crig::Providers::Gemini::Interactions::Content)) : String
    outputs.compact_map do |content|
      content.text.try(&.text) if content.kind.text?
    end.join("\n")
  end

  def self.track_event_id(state : StreamState, event_id : String?) : StreamState
    return state unless event_id
    StreamState.new(state.interaction_id, event_id, state.is_complete, state.saw_text)
  end

  # One streamed interaction event folds into the polling state: the created
  # event names the interaction, a text step delta proves the answer started
  # streaming, and the completed event ends the turn.
  def self.handle_stream_event(
    state : StreamState,
    event : Crig::Providers::Gemini::Interactions::InteractionSseEvent,
  ) : StreamState
    case event.kind
    in .interaction_created?
      interaction = event.interaction
      StreamState.new(
        interaction.try(&.id) || state.interaction_id,
        event.event_id || state.last_event_id,
        state.is_complete,
        state.saw_text,
      )
    in .step_delta?
      saw_text = state.saw_text || (event.delta.try(&.kind.text?) || false)
      StreamState.new(state.interaction_id, event.event_id || state.last_event_id, state.is_complete, saw_text)
    in .interaction_completed?
      interaction = event.interaction
      outputs = interaction.try(&.output_contents) || [] of Crig::Providers::Gemini::Interactions::Content
      StreamState.new(
        interaction.try(&.id) || state.interaction_id,
        event.event_id || state.last_event_id,
        true,
        state.saw_text || !extract_text(outputs).empty?,
      )
    in .interaction_status_update?, .step_start?, .step_stop?, .error?
      track_event_id(state, event.event_id)
    end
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
      .additional_params(JSON.parse(deep_research_params.to_json))
      .build
  end
end
