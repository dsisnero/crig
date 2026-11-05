require "../../../spec_helper"

# Phase 4 — OpenRouter's boundaries speak the unified error (`plans/v43.md`,
# "Retiring `CompletionError`", slice 4).
#
# OpenRouter rides the shared Chat conversion, so the same split applies: a
# conversion that *builds* a request raises `EncodeError.request`, a conversion
# that *reads* a reply raises `ProviderError.response`, and the reply envelope's
# own words are `ProviderError.provider`.
module Crig::Providers::OpenRouter
  describe "OpenRouter error boundaries (slice 4 of the unified error)" do
    describe "reply reading" do
      it "reports a reply with no choices as a response failure" do
        error = expect_raises(Crig::ProviderError, /Response contained no choices/) do
          CompletionResponse.from_json_value(JSON.parse(%({
            "id":"r1","object":"chat.completion","created":1,"model":"openrouter/test","choices":[]
          }))).to_completion_response
        end

        error.kind.response?.should be_true
        error.retryable?.should be_false
      end

      it "reports a reply whose message is not the assistant's as a response failure" do
        body = %({
          "id":"r1","object":"chat.completion","created":1,"model":"openrouter/test",
          "choices":[{"index":0,"message":{"role":"user","content":"hi"}}]
        })

        error = expect_raises(Crig::ProviderError, /valid message or tool call/) do
          CompletionResponse.from_json_value(JSON.parse(body)).to_completion_response
        end

        error.kind.response?.should be_true
      end

      it "reports an answerless reply as a response failure" do
        body = %({
          "id":"r1","object":"chat.completion","created":1,"model":"openrouter/test",
          "choices":[{"index":0,"finish_reason":"stop","message":{"role":"assistant","content":null}}]
        })

        error = expect_raises(Crig::ProviderError, /contained no message or tool call/) do
          CompletionResponse.from_json_value(JSON.parse(body)).to_completion_response
        end

        error.kind.response?.should be_true
      end

      it "reports an unknown message role as a response failure" do
        body = %({"role":"bogus","content":"hi"})

        error = expect_raises(Crig::ProviderError, /Unsupported OpenRouter message role/) do
          Message.from_json_value(JSON.parse(body))
        end

        error.kind.response?.should be_true
      end

      it "reports an unknown user content tag as a response failure" do
        error = expect_raises(Crig::ProviderError, /Unsupported OpenRouter user content type/) do
          UserContent.from_json_value(JSON.parse(%({"type":"bogus"})))
        end

        error.kind.response?.should be_true
      end

      it "reports an unknown assistant content tag as a response failure" do
        body = %({"role":"assistant","content":[{"type":"bogus"}]})

        error = expect_raises(Crig::ProviderError, /Unsupported OpenRouter assistant content type/) do
          Message.from_json_value(JSON.parse(body))
        end

        error.kind.response?.should be_true
      end

      it "reports an unknown reasoning detail tag as a response failure" do
        error = expect_raises(Crig::ProviderError, /Unsupported OpenRouter reasoning detail type/) do
          ReasoningDetails.from_json_value(JSON.parse(%({"type":"reasoning.bogus"})))
        end

        error.kind.response?.should be_true
      end

      it "keeps the reply envelope's own words as the provider's failure" do
        server = FakeOpenRouterChatServer.new do |_request|
          {
            content_type: "application/json",
            body:         %({"message":"model is overloaded"}),
          }
        end
        http_server = server.http_server
        address = http_server.bind_tcp("127.0.0.1", 0)
        spawn { http_server.listen }

        client = Client.new("test-key", "http://127.0.0.1:#{address.port}/api/v1")
        model = client.completion_model(QWEN_QWQ_32B)

        error = expect_raises(Crig::ProviderError, /model is overloaded/) do
          model.completion(Crig::Completion::Request::CompletionRequestBuilder.from_prompt("Hi").build)
        end

        error.kind.provider?.should be_true
        http_server.close
      end
    end

    describe "request building" do
      it "refuses an audio URL as a request failure" do
        audio = Crig::Completion::UserContent.audio_url(
          "https://example.com/audio.wav",
          Crig::Completion::AudioMediaType::WAV,
        )

        error = expect_raises(Crig::EncodeError, /does not support audio URLs/) do
          UserContent.from_core(audio)
        end

        error.provider_error.kind.request?.should be_true
      end

      it "refuses a tool result in user content as a request failure" do
        tool_result = Crig::Completion::UserContent.new(
          Crig::Completion::UserContent::Kind::ToolResult,
          tool_result: Crig::Completion::ToolResult.new(
            "call_1",
            Crig::OneOrMany(Crig::Completion::ToolResultContent).one(
              Crig::Completion::ToolResultContent.text("done"),
            ),
          ),
        )

        error = expect_raises(Crig::EncodeError, /handled as separate messages/) do
          UserContent.from_core(tool_result)
        end

        error.provider_error.kind.request?.should be_true
      end

      it "refuses an assistant image in the history as a request failure" do
        message = Crig::Completion::Message.new(
          Crig::Completion::Message::Role::Assistant,
          Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
            Crig::Completion::AssistantContent.image_base64(
              "SGVsbG8=",
              Crig::Completion::ImageMediaType::PNG,
            ),
          ),
        )

        error = expect_raises(Crig::EncodeError, /assistant image content in request history/) do
          Message.from_core_message(message)
        end

        error.provider_error.kind.request?.should be_true
      end

      it "refuses an OpenAI tool result without a call id as a request failure" do
        openai_message = Crig::Providers::OpenAI::Chat::Message.new(
          Crig::Providers::OpenAI::Chat::Message::Kind::ToolResult,
          tool_call_id: nil,
          tool_result_content: Crig::Providers::OpenAI::Chat::ToolResultContentValue.from_string("done"),
        )

        error = expect_raises(Crig::EncodeError, /Missing OpenAI tool_call_id/) do
          Message.from_openai(openai_message)
        end

        error.provider_error.kind.request?.should be_true
      end
    end
  end
end
