require "./operation/stamp"

module Crig
  struct RerankResult
    include JSON::Serializable

    getter index : Int32
    getter document : String?
    getter relevance_score : Float64

    def initialize(@index : Int32, @relevance_score : Float64, @document : String? = nil)
    end
  end

  # Ranked documents and normalized provider metadata (upstream
  # `rerank::RerankResponse`, #2538). Provider-specific data is available
  # through `raw`; the driver writes the provider, the transport request id
  # and the reply document, so a decoder only sets what the provider reported.
  struct RerankResponse
    include Crig::Operation::Stamp

    getter results : Array(RerankResult)
    # Provider-reported model identifier, or nil when omitted.
    property model : String?
    getter usage : Completion::Usage
    # Stable descriptor name of the provider that produced this response.
    property provider : String
    # Provider-assigned response-scoped identifier, when reported.
    property response_id : String?
    # Transport request id from the reply headers, when reported.
    property provider_request_id : String?
    # The provider's reply document.
    property raw : JSON::Any

    def initialize(
      @results : Array(RerankResult),
      @model : String? = nil,
      @usage : Completion::Usage = Completion::Usage.new,
      @provider : String = "",
      @response_id : String? = nil,
      @provider_request_id : String? = nil,
      @raw : JSON::Any = JSON::Any.new(nil),
    )
    end

    # The fields this reply contributes to `Outcome`'s envelope (upstream's
    # serde is flattened there, so the two writers agree): `model` is written
    # even when absent, the two request ids and a null `raw` are omitted, and
    # the usage reports only the counters the provider sent.
    def write_fields(json : JSON::Builder) : Nil
      json.field "results" do
        json.array { @results.each(&.to_json(json)) }
      end
      json.field "model", @model
      json.field "usage" { @usage.to_json(json) }
      json.field "provider", @provider
      if response_id = @response_id
        json.field "response_id", response_id
      end
      if provider_request_id = @provider_request_id
        json.field "provider_request_id", provider_request_id
      end
      unless @raw.raw.nil?
        json.field "raw" { @raw.to_json(json) }
      end
    end

    def to_json(json : JSON::Builder) : Nil
      json.object { write_fields(json) }
    end

    def self.new(pull : JSON::PullParser) : self
      value = JSON::Any.new(pull).as_h
      results = (value["results"]?.try(&.as_a?) || [] of JSON::Any).map do |entry|
        RerankResult.from_json(entry.to_json)
      end
      usage = value["usage"]?.try { |raw| Completion::Usage.from_json(raw.to_json) } || Completion::Usage.new
      new(
        results,
        model: value["model"]?.try(&.as_s?),
        usage: usage,
        provider: value["provider"]?.try(&.as_s?) || "",
        response_id: value["response_id"]?.try(&.as_s?),
        provider_request_id: value["provider_request_id"]?.try(&.as_s?),
        raw: value["raw"]? || JSON::Any.new(nil),
      )
    end
  end

  module RerankModel
    abstract def rerank(query : String, documents : Array(String)) : RerankResponse
  end
end
