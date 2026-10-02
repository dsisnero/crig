module Crig::Providers::Venice
  struct VeniceModelLister
    include Crig::Client::ModelLister(Client)

    getter client : Client

    def initialize(@client : Client)
    end

    def list_all : Crig::ModelList
      response = HTTP::Client.get(@client.build_uri("/models"), headers: HTTP::Headers{"Authorization" => "Bearer #{@client.api_key}", "Accept" => "application/json"})
      raise Crig::ModelListingError.api_error(response.status_code, response.body).to_s unless response.success?

      entries = JSON.parse(response.body)["data"].as_a.map do |entry|
        Crig::Model::Model.new(entry["id"].as_s, owned_by: entry["owned_by"]?.try(&.as_s?))
      end
      Crig::ModelList.new(entries)
    end
  end
end
