require "http/client"

module Crig
  module Providers
    module Anthropic
      struct AnthropicModelLister
        include Crig::Client::ModelLister(Crig::Providers::Anthropic::Client)

        getter client : Crig::Providers::Anthropic::Client

        def initialize(@client : Crig::Providers::Anthropic::Client)
        end

        def list_all : Crig::ModelList
          headers = HTTP::Headers{
            "x-api-key"         => @client.api_key.token,
            "anthropic-version" => "2023-06-01",
            "Accept"            => "application/json",
          }

          Crig::Providers::Internal::ModelListing.paginate_models do |cursor|
            path = "/v1/models"
            path += "?#{Crig::Providers::Internal::ModelListing.query_pair("after_id", cursor)}" if cursor
            response = HTTP::Client.get(@client.build_uri(path), headers: headers)
            unless response.success?
              raise Crig::ProviderError.from_http_response(response.status_code, response.body)
                .with_response_headers(response.headers)
            end

            parsed = JSON.parse(response.body)
            entries = parsed["data"].as_a.map do |entry|
              Crig::Model::Model.new(
                entry["id"].as_s,
                name: entry["display_name"].as_s,
              )
            end
            last_id = parsed["last_id"]?.try(&.as_s?)
            next_cursor = parsed["has_more"]?.try(&.as_bool) == true ? last_id.presence : nil
            {entries, next_cursor}
          end
        end
      end
    end
  end
end
