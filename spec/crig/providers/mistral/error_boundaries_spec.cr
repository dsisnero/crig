require "../../../spec_helper"

# Phase 4 — Mistral's boundaries speak the unified error (`plans/v43.md`,
# "Retiring `CompletionError`", slice 5).
#
# Ported from `providers/mistral/completion.rs` and
# `providers/mistral/completion/tests.rs`: the request builder's refusals are
# `EncodeError::request`, the reply decoders report `ProviderError`, and the
# reply envelope's own words are the provider's failure.
module Crig::Providers::Mistral
  describe "Mistral error boundaries (slice 5 of the unified error)" do
    describe "reply reading" do
      it "reports a reply with no choices as a response failure" do
        body = %({"id":"cmpl-1","object":"chat.completion","created":1,"model":"m","choices":[]})

        error = expect_raises(Crig::ProviderError, /Response contained no choices/) do
          CompletionResponse.from_json(body).to_completion_response
        end

        error.kind.response?.should be_true
        error.retryable?.should be_false
      end

      it "reports a reply whose message is not the assistant's as a response failure" do
        body = %({
          "id":"cmpl-1","object":"chat.completion","created":1,"model":"m",
          "choices":[{"index":0,"finish_reason":"stop","message":{"role":"user","content":"hi"}}]
        })

        error = expect_raises(Crig::ProviderError, /valid message or tool call/) do
          CompletionResponse.from_json(body).to_completion_response
        end

        error.kind.response?.should be_true
      end

      it "reports an answerless reply as a response failure" do
        body = %({
          "id":"cmpl-1","object":"chat.completion","created":1,"model":"m",
          "choices":[{"index":0,"finish_reason":"stop","message":{"role":"assistant","content":""}}]
        })

        error = expect_raises(Crig::ProviderError, /contained no message or tool call/) do
          CompletionResponse.from_json(body).to_completion_response
        end

        error.kind.response?.should be_true
      end

      it "reports an unknown role as a response failure" do
        error = expect_raises(Crig::ProviderError, /Unknown Mistral message role/) do
          Message.from_json_value(JSON.parse(%({"role":"bogus","content":"hi"})))
        end

        error.kind.response?.should be_true
      end

      it "reports a decoded tool message without its name as a response failure" do
        # The wire always names its tool, so this is the decode-side invariant a
        # hand-built message can still violate.
        message = Message.new(Message::Kind::Tool, "done", tool_call_id: "call_1")

        error = expect_raises(Crig::ProviderError, /Missing Mistral tool name/) do
          message.to_core_message
        end

        error.kind.response?.should be_true
      end

      it "reports malformed arguments on a completed tool call as a response failure" do
        body = %({
          "id":"cmpl-1","object":"chat.completion","created":1,"model":"m",
          "choices":[{"index":0,"finish_reason":"tool_calls","message":{"role":"assistant","content":null,
            "tool_calls":[{"id":"call_1","type":"function","function":{"name":"add","arguments":"{\\"x\\":"}}]}}]
        })

        error = expect_raises(Crig::ProviderError, /malformed tool arguments/) do
          CompletionResponse.from_json(body)
        end

        error.kind.response?.should be_true
      end

      it "reports an assistant image as a response failure on the streaming path" do
        content = Crig::Completion::AssistantContent.image_base64(
          "SGVsbG8=",
          Crig::Completion::ImageMediaType::PNG,
        )

        error = expect_raises(Crig::ProviderError, /Image content is not supported/) do
          Mistral.assistant_content_to_streaming_choice(content)
        end

        error.kind.response?.should be_true
      end

      it "keeps the reply envelope's own words as the provider's failure" do
        server = FakeOpenAIChatServer.new do |_request|
          {
            content_type: "application/json",
            body:         %({"message":"invalid model"}),
          }
        end
        http_server = server.http_server
        address = http_server.bind_tcp("127.0.0.1", 0)
        spawn { http_server.listen }

        client = Client.new("test-key", "http://127.0.0.1:#{address.port}")
        model = client.completion_model(MISTRAL_SMALL)

        error = expect_raises(Crig::ProviderError, /invalid model/) do
          model.completion(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Hi").build)
        end

        error.kind.provider?.should be_true
        http_server.close
      end
    end

    describe "request building" do
      it "refuses a video content part as a request failure" do
        request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("ignored")
          .additional_params(JSON.parse(%({"messages":[{"role":"user","content":[
            {"type":"video_url","video_url":{"url":"data:video/mp4;base64,AAAA"}}
          ]}]})))
          .build

        error = expect_raises(Crig::EncodeError, /video_url/) do
          MistralCompletionRequest.from_request(MISTRAL_SMALL, request).to_json_value
        end

        error.provider_error.kind.request?.should be_true
      end

      it "refuses an untyped content part as a request failure" do
        request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("ignored")
          .additional_params(JSON.parse(%({"messages":[{"role":"user","content":[42]}]})))
          .build

        error = expect_raises(Crig::EncodeError, /untyped/) do
          MistralCompletionRequest.from_request(MISTRAL_SMALL, request).to_json_value
        end

        error.provider_error.kind.request?.should be_true
      end

      it "refuses a specific tool choice with several names as a request failure" do
        request = Crig::Completion::Request::CompletionRequestBuilder.from_prompt("hi")
          .tool_choice(Crig::Completion::ToolChoice.specific(["add", "subtract"]))
          .build

        error = expect_raises(Crig::EncodeError, /exactly one function name/) do
          MistralCompletionRequest.from_request(MISTRAL_SMALL, request)
        end

        error.provider_error.kind.request?.should be_true
      end
    end
  end
end
