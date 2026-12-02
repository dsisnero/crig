require "../../../spec_helper"

# Phase 4 — Ollama's boundaries speak the unified error (`plans/v43.md`,
# "Retiring `CompletionError`", slice 5).
#
# Ported from `providers/ollama.rs`, `providers/ollama/tests.rs` and
# `providers/ollama/wire.rs`: the request builder's refusals are
# `EncodeError::request`/`MessageError`, the stream and unary decoders report
# `ProviderError`, and a non-success reply keeps its whole reply.
module Crig::Providers::Ollama
  describe "Ollama error boundaries (slice 5 of the unified error)" do
    describe "reply reading" do
      it "reports a reply whose message is not the assistant's as a response failure" do
        response = CompletionResponse.from_json(%({
          "model":"llama3","created_at":"2026-01-01T00:00:00Z","done":true,
          "message":{"role":"user","content":"hi"}
        }))

        error = expect_raises(Crig::ProviderError, /does not include an assistant message/) do
          response.to_completion_response
        end

        error.kind.response?.should be_true
        error.retryable?.should be_false
      end

      it "reports an answerless reply as a response failure" do
        response = CompletionResponse.from_json(%({
          "model":"llama3","created_at":"2026-01-01T00:00:00Z","done":true,
          "message":{"role":"assistant","content":""}
        }))

        error = expect_raises(Crig::ProviderError, /No content provided/) do
          response.to_completion_response
        end

        error.kind.response?.should be_true
      end

      it "reports an unknown role as a response failure" do
        error = expect_raises(Crig::ProviderError, /Unknown Ollama role/) do
          Message.from_json_value(JSON.parse(%({"role":"bogus","content":"hi"})))
        end

        error.kind.response?.should be_true
      end

      it "reports a 200 reply that is not a record as a decode failure" do
        # The wire reads the daemon's record shape, as upstream's does: a body
        # that is not one is a decode failure. The legacy model's own envelope
        # handling is gone with it.
        server = LocalSpecServer.start do |context|
          context.response.status_code = 200
          context.response.content_type = "application/json"
          context.response.print(%({"message":"model 'nope' not found"}))
        end
        next unless server
        client = Client.new(Crig::Nothing.new, server.base_url)
        model = client.completion_model("llama3")

        error = expect_raises(Crig::ProviderError) do
          model.completion(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Hi").build)
        end
        error.kind.json?.should be_true
      end

      it "keeps a refused streamed request's status, body and headers" do
        server = LocalSpecServer.start do |context|
          context.response.status_code = 429
          context.response.headers["retry-after"] = "7"
          context.response.content_type = "application/json"
          context.response.print(%({"error":"rate limited"}))
        end
        next unless server
        client = Client.new(Crig::Nothing.new, server.base_url)
        model = client.completion_model("llama3")

        error = expect_raises(Crig::ProviderError) do
          model.stream(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Hi").build).finish
        end

        error.provider_response_status.should eq(429)
        error.provider_response_body.should eq(%({"error":"rate limited"}))
        error.provider_response_headers.not_nil!["retry-after"].should eq("7")
        error.retryable?.should be_true
      end
    end

    describe "request building" do
      it "refuses additional_params that are not an object" do
        request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hi")
          .additional_params(JSON.parse("true"))
          .build

        error = expect_raises(Crig::EncodeError, /additional_params must be an object/) do
          OllamaCompletionRequest.from_request("llama3", request)
        end

        error.provider_error.kind.request?.should be_true
      end

      it "refuses an unsupported user content kind" do
        message = Crig::Completion::Message.new(
          Crig::Completion::Message::Role::User,
          Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
            Crig::Completion::UserContent.video_url("https://example.com/clip.mp4"),
          ),
        )

        error = expect_raises(Crig::EncodeError, /Unsupported Ollama user content/) do
          Message.from_core_message(message)
        end

        error.provider_error.kind.request?.should be_true
      end
    end
  end
end
