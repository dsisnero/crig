require "../../../spec_helper"

module Crig::Providers::Gemini
  describe "Gemini error boundaries (slice 3 of the unified error)" do
    describe "reply reading" do
      it "reports a reply with no candidates as a truncation" do
        # Upstream's v0.43 decoder names the missing end, not a missing
        # candidate: a whole reply that never stated a finish reason did not
        # end.
        error = expect_raises(Crig::ProviderError) do
          gemini_unary(%({}))
        end

        error.truncated?.should be_true
        error.retryable?.should be_true
      end

      it "keeps a blocked prompt as the provider's own response" do
        error = expect_raises(Crig::ProviderError) do
          gemini_unary(%({"promptFeedback":{"blockReason":"SAFETY"}}))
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
        error = expect_raises(Crig::ProviderError) do
          gemini_unary(%({"promptFeedback":{"blockReason":"OTHER"}}))
        end

        error.kind.provider_response?.should be_true
        reply = error.provider_response.should_not be_nil
        reply.code.should eq("OTHER")
        reply.refusal?.should_not be_true
        error.retryable?.should be_true
      end

      it "keeps a tool-protocol terminal under the shared finish policy" do
        response = gemini_unary(%({"candidates":[{"finishReason":"MALFORMED_FUNCTION_CALL","finishMessage":"bad call"}]}))
        response.finish_reason.try(&.to_wire).should eq("MALFORMED_FUNCTION_CALL")
        response.raw["candidates"][0]["finishMessage"].as_s.should eq("bad call")
        response.stop.kind.error?.should be_true
        response.stop.reason.should eq("Provider finish_reason: MALFORMED_FUNCTION_CALL")
      end

      it "keeps a candidate without content as an empty completed reply" do
        response = gemini_unary(%({"candidates":[{"finishReason":"STOP"}]}))
        response.choice.should be_empty
        response.finish_reason.try(&.kind.stop?).should be_true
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

      it "folds an interaction with no content to an empty reply, not an invented error" do
        # Upstream's Interactions decoder invents no empty-reply failure: a
        # resource whose steps state no content ends the reply with the finish
        # reason its status gives and an empty choice. (The port's retired
        # `InteractionsCompletionModel` used to raise here; nothing upstream
        # does.)
        response = gemini_interactions_unary(%({"id":"i-1","status":"completed","steps":[]}))

        response.choice.should be_empty
        response.response_id.should eq("i-1")
        response.finish_reason.not_nil!.kind.stop?.should be_true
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
