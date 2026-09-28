require "../../../spec_helper"

module Crig::Providers::Anthropic
  describe Content do
    it "round-trips document metadata and citation configuration through generic content" do
      wire = Content.from_json_value(JSON.parse(%({
        "type":"document",
        "source":{"type":"text","media_type":"text/plain","data":"Hello"},
        "title":"Doc1",
        "context":"ctx",
        "citations":{"enabled":true}
      })))
      wire_json = Crig::Providers::OpenAI.build_json_any { |json| wire.to_json(json) }
      wire_json["title"].as_s.should eq("Doc1")
      wire_json["context"].as_s.should eq("ctx")
      wire_json["citations"]["enabled"].as_bool.should be_true

      core = Message.new(Role::User, Crig::OneOrMany(Content).one(wire)).to_core_message
      document = core.content.first.as(Crig::Completion::UserContent).document.not_nil!
      document.additional_params.not_nil!["title"].as_s.should eq("Doc1")
      document.additional_params.not_nil!["citations"]["enabled"].as_bool.should be_true

      replayed = Message.from_core_message(core)
      replayed_json = Crig::Providers::OpenAI.build_json_any { |json| replayed.to_json(json) }
      replayed_json["content"][0]["context"].as_s.should eq("ctx")
    end
  end
end
