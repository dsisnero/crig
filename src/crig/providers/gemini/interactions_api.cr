require "json"
require "./interactions_api/thinking_summaries"
require "./interactions_api/speech_config"
require "./interactions_api/agent_config"
require "./interactions_api/interaction_status"
require "./interactions_api/interactions_wire"
require "./interactions_api/interaction_resume"

module Crig::Providers::Gemini::Interactions
  def self.build_interaction_stream_path(interaction_id : String, last_event_id : String? = nil) : String
    query = HTTP::Params.new
    query.add("stream", "true")
    query.add("last_event_id", last_event_id) if last_event_id
    "/v1beta/interactions/#{interaction_id}?#{query}"
  end
end
