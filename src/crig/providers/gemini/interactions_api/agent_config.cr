module Crig::Providers::Gemini::Interactions
  struct AgentConfig
    enum Kind
      Dynamic
      DeepResearch
    end

    getter kind : Kind
    getter thinking_summaries : ThinkingSummaries?

    def initialize(@kind : Kind, @thinking_summaries : ThinkingSummaries? = nil)
    end

    def self.dynamic : self
      new(Kind::Dynamic)
    end

    def self.deep_research(thinking_summaries : ThinkingSummaries? = nil) : self
      new(Kind::DeepResearch, thinking_summaries)
    end

    def to_json(json : JSON::Builder) : Nil
      json.object do
        case @kind
        in .dynamic?
          json.field "type", "dynamic"
        in .deep_research?
          json.field "type", "deep-research"
          if thinking_summaries = @thinking_summaries
            json.field "thinking_summaries", thinking_summaries
          end
        end
      end
    end

    def self.new(pull : JSON::PullParser)
      value = JSON::Any.new(pull)
      kind = value["type"].as_s
      case kind
      when "dynamic"
        dynamic
      when "deep-research"
        deep_research(
          value["thinking_summaries"]?.try { |entry| ThinkingSummaries.from_json(entry.to_json) }
        )
      else
        raise Crig::ProviderError.response("Unknown Gemini interactions agent config")
      end
    end
  end
end
