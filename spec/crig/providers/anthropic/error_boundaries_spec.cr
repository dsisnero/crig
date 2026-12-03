require "../../../support/anthropic_native"
require "../../../spec_helper"

# Phase 4 — Anthropic's boundaries speak the unified error (`plans/v43.md`,
# "Retiring `CompletionError`", slice 5).
#
# Ported from `providers/anthropic/completion.rs`,
# `providers/anthropic/streaming.rs` and
# `providers/anthropic/completion/tests.rs`: a tool choice or cache control the
# adapter cannot encode is a request failure, an empty reply outside Anthropic's
# legal terminals is a response failure, and a non-success reply keeps its
# status, body, headers and request id.
module Crig::Providers::Anthropic
  describe "Anthropic error boundaries (slice 5 of the unified error)" do
    describe "reply reading" do
      it "keeps empty native terminals without fabricated content" do
        %w[end_turn tool_use].each do |reason|
          AnthropicNative.decode([] of JSON::Any, reason).choice.should be_empty
        end
      end

      it "reports a malformed text delta as a response failure" do
        frames = [JSON.parse(%({"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":42}}))]
        error = expect_raises(Crig::ProviderError, /carries no string/) { MessagesNativeHistory.decode(frames) }
        error.kind.response?.should be_true
      end

      it "keeps a streamed error event's payload as the provider's reply" do
        server = LocalSpecServer.start do |context|
          context.response.content_type = "text/event-stream"
          context.response.print("data: " +
                                 %({"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}) + "\n\n")
        end
        next unless server
        client = Client.new("key", server.base_url)
        model = client.completion_model(CLAUDE_SONNET_4_6)

        error = expect_raises(Crig::ProviderError) do
          model.stream(
            Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Hi").max_tokens(16).build
          ).finish
        end

        error.kind.provider_response?.should be_true
        error.provider_response_body.not_nil!.should contain("overloaded_error")
      end

      it "keeps a refused request's status, body, headers and request id" do
        server = LocalSpecServer.start do |context|
          context.response.status_code = 429
          context.response.headers["request-id"] = "req_anthropic_1"
          context.response.headers["retry-after"] = "9"
          context.response.content_type = "application/json"
          context.response.print(%({"type":"error","error":{"type":"rate_limit_error","message":"slow down"}}))
        end
        next unless server
        client = Client.new("key", server.base_url)
        model = client.completion_model(CLAUDE_SONNET_4_6)

        error = expect_raises(Crig::ProviderError) do
          model.completion(
            Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Hi").max_tokens(16).build
          )
        end

        error.provider_response_status.should eq(429)
        error.provider_response_headers.not_nil!["retry-after"].should eq("9")
        error.provider_request_id.should eq("req_anthropic_1")
        error.retryable?.should be_true
      end
    end

    describe "request building" do
      it "refuses a specific tool choice with several names as a request failure" do
        error = expect_raises(Crig::EncodeError, "Only one tool may be specified to be used by Claude") do
          AnthropicNative.sent(AnthropicNative.request(tools: [AnthropicNative.tool("a"), AnthropicNative.tool("b")], choice: Crig::Completion::ToolChoice.specific(["a", "b"])))
        end

        error.provider_error.kind.request?.should be_true
      end

      it "refuses a request without max_tokens as a request failure" do
        request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hi").build

        error = expect_raises(Crig::EncodeError, /max_tokens/) do
          AnthropicNative.body("custom-model", request)
        end

        error.provider_error.kind.request?.should be_true
      end

      it "refuses additional_params that are not an object as a request failure" do
        request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hi")
          .max_tokens(16)
          .additional_params(JSON.parse("true"))
          .build

        error = expect_raises(Crig::EncodeError, /additional_params/) do
          AnthropicNative.body("custom-model", request)
        end

        error.provider_error.kind.request?.should be_true
      end

      it "refuses an unreadable cache_control payload as a request failure" do
        request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hi")
          .max_tokens(16)
          .additional_params(JSON.parse(%({"cache_control":{"type":"bogus"}})))
          .build

        error = expect_raises(Crig::EncodeError, /cache_control/) do
          AnthropicNative.body("custom-model", request)
        end

        error.provider_error.kind.request?.should be_true
      end
    end
  end
end
