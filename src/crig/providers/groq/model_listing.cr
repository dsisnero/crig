module Crig
  module Providers
    module Groq
      struct GroqModelLister
        include Crig::Client::ModelLister(Crig::Providers::Groq::Client)

        getter client : Crig::Providers::Groq::Client

        def initialize(@client : Crig::Providers::Groq::Client)
        end

        def list_all : Crig::ModelList
          response = HTTP::Client.get(
            @client.build_uri("/models"),
            headers: HTTP::Headers{"Authorization" => "Bearer #{@client.api_key.token}", "Accept" => "application/json"},
          )
          unless response.success?
            raise Crig::ProviderError.from_http_response(response.status_code, response.body)
              .with_response_headers(response.headers)
          end

          entries = JSON.parse(response.body)["data"].as_a.map do |entry|
            Crig::Model::Model.new(
              entry["id"].as_s,
              name: entry["name"]?.try(&.as_s),
              owned_by: entry["owned_by"]?.try(&.as_s),
              created_at: entry["created"]?.try(&.as_i64),
              context_length: entry["context_window"]?.try(&.as_i),
            )
          end
          Crig::ModelList.new(entries)
        end
      end
    end
  end
end
