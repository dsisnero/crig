require "../../../spec_helper"

# Phase 4 — Cohere's boundaries speak the unified error (`plans/v43.md`,
# "Retiring `CompletionError`", slice 5).
#
# Ported from `providers/cohere/completion.rs`, `providers/cohere/streaming.rs`
# and `providers/cohere/completion/tests.rs`: a tool choice Cohere has no
# encoding for is a request failure before the socket, a reply that does not
# carry an assistant message is a response failure, and a non-success reply
# keeps its whole reply.
module Crig::Providers::Cohere
  describe "Cohere error boundaries (slice 5 of the unified error)" do
    describe "reply reading" do
      it "reports a reply whose message is not the assistant's as a response failure" do
        body = %({
          "id":"r1","generation_id":"g1",
          "message":{"role":"user","content":[{"type":"text","text":"hi"}]},
          "finish_reason":"COMPLETE"
        })

        error = expect_raises(Crig::ProviderError, /assistant message/) do
          CompletionResponse.from_json_value(JSON.parse(body)).to_crig_response
        end

        error.kind.response?.should be_true
      end

      it "reports an unknown message role as a response failure" do
        error = expect_raises(Crig::ProviderError, /Unknown Cohere message role/) do
          Message.from_json_value(JSON.parse(%({"role":"bogus","content":[]})))
        end

        error.kind.response?.should be_true
      end

      it "reports an unknown user content tag as a response failure" do
        error = expect_raises(Crig::ProviderError, /Unknown Cohere user content type/) do
          UserContent.from_json_value(JSON.parse(%({"type":"bogus"})))
        end

        error.kind.response?.should be_true
      end

      it "reports an unknown assistant content tag as a response failure" do
        error = expect_raises(Crig::ProviderError, /Unknown Cohere assistant content type/) do
          AssistantContent.from_json_value(JSON.parse(%({"type":"bogus"})))
        end

        error.kind.response?.should be_true
      end

      it "reports an unknown citation source as a response failure" do
        error = expect_raises(Crig::ProviderError, /Unknown Cohere citation source type/) do
          Source.from_json_value(JSON.parse(%({"type":"bogus"})))
        end

        error.kind.response?.should be_true
      end

      it "reports an unknown tool result content tag as a response failure" do
        error = expect_raises(Crig::ProviderError, /Unknown Cohere tool result content/) do
          ToolResultContent.from_json_value(JSON.parse(%({"type":"bogus"})))
        end

        error.kind.response?.should be_true
      end

      it "reports a malformed streaming frame as a JSON failure" do
        error = expect_raises(Crig::ProviderError) do
          Streaming::StreamingEvent.classify("{not json")
        end

        error.kind.json?.should be_true
      end

      it "reports a defective known streaming frame as a response failure" do
        error = expect_raises(Crig::ProviderError) do
          Streaming::StreamingEvent.classify(%({"type":"content-delta","delta":42}))
        end

        error.kind.response?.should be_true
      end

      it "reports an unknown streaming event type as a response failure" do
        # `classify` skips a type this client version does not know (forward
        # compatibility); the decoder itself refuses one it cannot model.
        Streaming::StreamingEvent.classify(%({"type":"bogus-event"})).should be_nil

        error = expect_raises(Crig::ProviderError, /Unknown Cohere streaming event type/) do
          Streaming::StreamingEvent.from_json_value(JSON.parse(%({"type":"bogus-event"})))
        end

        error.kind.response?.should be_true
      end

      it "keeps the reply envelope's own words as the provider's failure" do
        server = LocalSpecServer.start do |context|
          context.response.status_code = 200
          context.response.content_type = "application/json"
          context.response.print(%({"message":"invalid api token"}))
        end
        next unless server
        client = Client.new("key", server.base_url)
        model = client.completion_model(COMMAND_R)

        error = expect_raises(Crig::ProviderError, /invalid api token/) do
          model.completion(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Hi").build)
        end

        error.kind.provider?.should be_true
      end

      it "keeps a refused streamed request's status, body and headers" do
        server = LocalSpecServer.start do |context|
          context.response.status_code = 503
          context.response.headers["retry-after"] = "3"
          context.response.content_type = "application/json"
          context.response.print(%({"message":"overloaded"}))
        end
        next unless server
        client = Client.new("key", server.base_url)
        model = client.completion_model(COMMAND_R)

        error = expect_raises(Crig::ProviderError) do
          model.stream(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Hi").build).finish
        end

        error.provider_response_status.should eq(503)
        error.provider_response_body.should eq(%({"message":"overloaded"}))
        error.provider_response_headers.not_nil!["retry-after"].should eq("3")
        error.retryable?.should be_true
      end
    end
  end
end
