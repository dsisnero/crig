require "../../../spec_helper"

describe "OpenAI Responses service tiers" do
  {"standard", "priority", "provider_experimental"}.each do |tier|
    it "retains #{tier.inspect} from a response" do
      response = Crig::Providers::OpenAI::CompletionResponsePayload.from_json(%({
        "id":"resp","object":"response","created_at":0,"status":"completed","model":"gpt","output":[],"service_tier":#{tier.to_json}
      }))

      parameters = Crig::Providers::OpenAI::AdditionalParameters.from_json_value(response.additional_parameters)
      parameters.service_tier.not_nil!.to_wire.should eq(tier)
    end
  end
end
