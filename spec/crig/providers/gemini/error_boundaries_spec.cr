require "../../../spec_helper"

# Phase 4 — Gemini's boundaries speak the unified error (`plans/v43.md`,
# "Retiring `CompletionError`", slice 3).
#
# Each cell pins the classification upstream gives the same failure:
# `providers/gemini/cached_content/tests.rs` and
# `cached_content/exhaustive_validation_tests.rs` (a cache handle or an empty
# cache is a request failure), `cached_content/status_triage_tests.rs` (403/404
# on an existing handle is `CacheExpired`), `providers/gemini/completion.rs`
# (a blocked prompt is the provider's response, a tool-protocol finish reason
# is a response failure) and `model_listing/tests.rs` (an entry without a
# usable id is a response failure naming why).
module Crig::Providers::Gemini
  describe "Gemini error boundaries (slice 3 of the unified error)" do
    describe "reply reading" do
      it "reports a reply with no candidates as a response failure" do
        error = expect_raises(Crig::ProviderError, /No response candidates/) do
          GenerateContentResponse.from_json(%({})).to_completion_response
        end

        error.kind.response?.should be_true
        error.retryable?.should be_false
      end

      it "keeps a blocked prompt as the provider's own response" do
        response = GenerateContentResponse.from_json(%({"promptFeedback":{"blockReason":"SAFETY"}}))

        error = expect_raises(Crig::ProviderError) do
          response.to_completion_response
        end

        error.kind.provider_response?.should be_true
        error.preserved_reply?.should be_true
        reply = error.provider_response.should_not be_nil
        reply.code.should eq("SAFETY")
        reply.refusal?.should be_true
        reply.status.should be_nil
        error.retryable?.should be_false
      end

      it "keeps an unknown block reason retryable and not a refusal" do
        response = GenerateContentResponse.from_json(%({"promptFeedback":{"blockReason":"OTHER"}}))

        error = expect_raises(Crig::ProviderError) do
          response.to_completion_response
        end

        error.kind.provider_response?.should be_true
        reply = error.provider_response.should_not be_nil
        reply.code.should eq("OTHER")
        reply.refusal?.should_not be_true
        error.retryable?.should be_true
      end

      it "reports a tool-protocol finish reason as a response failure" do
        response = GenerateContentResponse.from_json(%({
          "candidates":[{"finishReason":"MALFORMED_FUNCTION_CALL","finishMessage":"bad call"}]
        }))

        error = expect_raises(Crig::ProviderError, /Gemini stopped with finish_reason=/) do
          response.to_completion_response
        end

        error.kind.response?.should be_true
      end

      it "reports a candidate without content as a response failure" do
        response = GenerateContentResponse.from_json(%({
          "candidates":[{"finishReason":"STOP"}]
        }))

        error = expect_raises(Crig::ProviderError, /candidate missing content/) do
          response.to_completion_response
        end

        error.kind.response?.should be_true
      end

      it "reports an unreadable cached content reply as a JSON failure" do
        error = expect_raises(Crig::ProviderError) do
          Gemini.classify_cached_content_reply(%({"name":5}))
        end

        error.kind.json?.should be_true
      end

      it "reports a cached content reply of the other shape as a response failure" do
        resource = Gemini.classify_cached_content_reply(%({"name":"cachedContents/a"}))
        page = Gemini.classify_cached_content_reply(%({"cachedContents":[]}))

        first = expect_raises(Crig::ProviderError, /not a listing page/) do
          resource.entries
        end
        first.kind.response?.should be_true

        second = expect_raises(Crig::ProviderError, /not one cached content/) do
          page.resource
        end
        second.kind.response?.should be_true
      end

      it "reports an unknown interaction content tag as a response failure" do
        error = expect_raises(Crig::ProviderError, /Unknown Gemini interactions content type/) do
          Interactions::Content.from_json(%({"type":"bogus"}))
        end

        error.kind.response?.should be_true
      end

      it "reports an interaction with no outputs as a response failure" do
        interaction = Interactions::Interaction.from_json(%({"id":"i-1","outputs":[]}))
        model = Interactions::InteractionsCompletionModel.new(
          Gemini::InteractionsClient.new("dummy-key"),
          "gemini-2.5-flash",
        )

        error = expect_raises(Crig::ProviderError, /Interaction contained no outputs/) do
          model.interaction_to_completion_response(interaction)
        end

        error.kind.response?.should be_true
      end
    end

    describe "request building" do
      it "refuses a system message in the chat history as a request failure" do
        error = expect_raises(Crig::EncodeError, /System messages/) do
          Gemini::Content.from_message(Crig::Completion::Message.system("instruction"))
        end

        error.provider_error.kind.request?.should be_true
      end

      it "refuses a tool schema it cannot convert as a request failure" do
        tool = Crig::Completion::ToolDefinition.new("probe", "probe", JSON.parse(%([1,2])))

        error = expect_raises(Crig::EncodeError, /could not be converted to a schema/) do
          Gemini::Tool.from_tool_definitions([tool])
        end

        error.provider_error.kind.request?.should be_true
      end

      it "refuses a schema reference it cannot resolve as a request failure" do
        error = expect_raises(Crig::EncodeError, /\$defs must be an object/) do
          Gemini.flatten_schema(JSON.parse(%({"$defs": 5})))
        end

        error.provider_error.kind.request?.should be_true
      end

      it "refuses an unreadable cache handle before the socket" do
        error = expect_raises(Crig::EncodeError, /not a cached content handle/) do
          Gemini.cached_content_resource_path("abc?stale")
        end

        error.provider_error.kind.request?.should be_true
      end

      it "refuses an empty cache as a request failure" do
        error = expect_raises(Crig::EncodeError, /needs contents or a system instruction/) do
          Gemini::NewCachedContent.new("gemini-2.5-flash").validate
        end

        error.provider_error.kind.request?.should be_true
      end

      it "refuses a cached content request that sets the cache twice" do
        request = Gemini::GenerateContentRequest.new([] of Gemini::Content)

        error = expect_raises(Crig::EncodeError, /set cached content twice/) do
          request.with_cached_content("cachedContents/one")
          request.with_cached_content("cachedContents/two")
        end

        error.provider_error.kind.request?.should be_true
      end

      it "refuses a response format with no media type as a request failure" do
        request = Crig::Completion::Request::CompletionRequestBuilder
          .from_prompt("hi")
          .additional_params(JSON.parse(%({"response_format":{"type":"json_schema"}})))
          .build

        error = expect_raises(Crig::EncodeError, /response_mime_type is required/) do
          Interactions.create_request_body("gemini-2.5-flash", request, false)
        end

        error.provider_error.kind.request?.should be_true
      end
    end
  end
end
