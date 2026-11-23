require "../../../spec_helper"
require "../../../support/responses_wire_fold"

# Upstream `providers/openai/responses_api/streaming/tests.rs`: a reply the
# provider failed mid-stream is the provider's failure, not an unknown frame.
# The `response.failed` chunk (with or without a code) and a bare `error` event
# both surface as the provider's response, preserving the payload it stated.
module Crig::Providers::OpenAI
  module ResponsesFailureFixtures
    def self.sse(events : Array(JSON::Any)) : String
      events.map { |event| "data: #{event.to_json}\n\n" }.join
    end

    def self.model : ResponsesCompletionModel
      ResponsesCompletionModel.new(Client.new("test-key"), "gpt-4o")
    end

    # What folding the reply through the wire raises.
    def self.failure(events : Array(JSON::Any)) : Crig::ProviderError
      begin
        responses_wire_fold(events)
      rescue error : Crig::ProviderError
        return error
      end
      raise "the reply must fail"
    end

    # A `response.failed` event whose response carries `code` (empty when the
    # provider states none) and `message`.
    def self.failed_event(sequence : Int64, code : String, message : String) : JSON::Any
      JSON.parse({
        "type"            => "response.failed",
        "sequence_number" => sequence,
        "response"        => {
          "id"         => "resp_1",
          "object"     => "response",
          "created_at" => 1,
          "status"     => "failed",
          "model"      => "gpt-4o",
          "error"      => {"code" => code, "message" => message},
          "output"     => [] of JSON::Any,
          "tools"      => [] of JSON::Any,
        },
      }.to_json)
    end
  end

  describe ResponsesCompletionModel do
    describe "failed stream chunks (upstream #2631)" do
      it "surfaces a response.failed chunk as the provider's response" do
        error = ResponsesFailureFixtures.failure([
          ResponsesFailureFixtures.failed_event(1, "", "maximum context length exceeded"),
        ])

        error.kind.provider_response?.should be_true
        error.provider_response.try(&.status).should be_nil
        body = error.provider_response.try(&.body) || ""
        body.should contain("response.failed")
        body.should contain("maximum context length exceeded")
      end

      it "keeps the code a failed chunk states" do
        error = ResponsesFailureFixtures.failure([
          ResponsesFailureFixtures.failed_event(1, "context_length_exceeded", "maximum context length exceeded"),
        ])

        error.kind.provider_response?.should be_true
        body = error.provider_response.try(&.body) || ""
        body.should contain("response.failed")
        body.should contain("context_length_exceeded")
        body.should contain("maximum context length exceeded")
      end

      it "preserves a bare error event's whole payload" do
        error = ResponsesFailureFixtures.failure([
          JSON.parse(%({"type":"error","error":{"message":"boom","code":"server_error","type":"server_error"}})),
        ])

        error.kind.provider_response?.should be_true
        error.provider_response.try(&.status).should be_nil
        body = error.provider_response.try(&.body) || ""
        body.should contain("boom")
        body.should contain("server_error")
      end
    end
  end
end
