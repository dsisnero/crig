require "../../../spec_helper"

# A Responses reply states its service tier at the top level, and the live
# envelope reader (`Extension::Envelope.from_reply`) keeps it as stated.
describe "OpenAI Responses service tiers" do
  {"standard", "priority", "provider_experimental"}.each do |tier|
    it "retains #{tier.inspect} from a response" do
      reply = JSON.parse(%({
        "id":"resp","object":"response","status":"completed","model":"gpt","output":[],
        "service_tier":#{tier.to_json}
      }))

      Crig::Providers::OpenAI::Envelope.from_reply(reply).service_tier.should eq(tier)
    end
  end
end
