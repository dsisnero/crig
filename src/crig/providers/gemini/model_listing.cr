require "http/client"

module Crig
  module Providers
    module Gemini
      struct GeminiModelLister
        include Crig::Client::ModelLister(Crig::Providers::Gemini::Client)

        getter client : Crig::Providers::Gemini::Client

        def initialize(@client : Crig::Providers::Gemini::Client)
        end

        def list_all : Crig::ModelList
          headers = HTTP::Headers{"Accept" => "application/json"}

          Crig::Providers::Internal::ModelListing.paginate_models do |cursor|
            path = "/v1beta/models?pageSize=1000"
            path += "&#{Crig::Providers::Internal::ModelListing.query_pair("pageToken", cursor)}" if cursor
            response = HTTP::Client.get(@client.build_uri(path), headers: headers)
            unless response.success?
              raise Crig::ProviderError.from_http_response(response.status_code, response.body)
                .with_response_headers(response.headers)
            end

            parsed = JSON.parse(response.body)
            entries = parsed["models"]?.try(&.as_a) || [] of JSON::Any
            models = entries.map do |entry|
              id = entry["baseModelId"]?.try(&.as_s?).presence || entry["name"].as_s.lchop("models/").presence || raise Crig::ProviderError.response("Gemini model entry missing usable baseModelId and name")
              Crig::Model::Model.new(
                id,
                name: entry["displayName"]?.try(&.as_s),
                description: entry["description"]?.try(&.as_s),
                context_length: entry["inputTokenLimit"]?.try(&.as_i),
              )
            end
            {models, parsed["nextPageToken"]?.try(&.as_s?).presence}
          end
        end
      end
    end
  end
end
