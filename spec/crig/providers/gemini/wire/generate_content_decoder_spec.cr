require "../../../../spec_helper"

# The GenerateContent decoder (upstream
# `providers/gemini/streaming.rs::GenerateContentDecoder`): one state machine
# folds a buffered `generateContent` body and a `streamGenerateContent` SSE
# stream alike, so the two shapes of one turn normalize identically.
#
# The cells are upstream's, from `providers/gemini/streaming/tests.rs` (the
# terminal emission, the truncation, the in-band failures) and
# `providers/gemini/completion/tests.rs` (the part merging, the signatures, the
# raw inline part, and the unary/streamed equivalence).
module GeminiWireSpec
  FLASH          = "gemini-2.5-flash"
  THINKING_MODEL = "gemini-3-flash-preview"

  # A content chunk: one text part, the id and model it states.
  CONTENT_CHUNK = %({"candidates":[{"content":{"parts":[{"text":"hi"}],"role":"model"}}],"responseId":"resp-1","modelVersion":"gemini-2.5-pro"})

  # The terminal chunk of the same turn.
  TERMINAL_CHUNK = %({"candidates":[{"content":{"parts":[{"text":"!"}],"role":"model"},"finishReason":"STOP"}],"usageMetadata":{"promptTokenCount":5,"candidatesTokenCount":2,"totalTokenCount":7},"responseId":"resp-1","modelVersion":"gemini-2.5-pro"})

  # What `stream.next_item` raised, for a reply expected to fail.
  def self.drain(stream) : {Array(String), Crig::ProviderError?}
    texts = [] of String
    error = nil
    begin
      while item = stream.next_item
        next unless item.kind.event?
        event = item.event || next
        if event.event.text? && (text = event.text)
          texts << text
        end
      end
    rescue failure : Crig::ProviderError
      error = failure
    end
    {texts, error}
  end
end

private alias GeminiDecoder = Crig::Providers::Gemini::Wire::GenerateContentDecoder

describe GeminiDecoder do
  describe "frame classification" do
    it "reads any of the four markers as a chunk" do
      [
        %({"candidates":[{"content":{"parts":[{"text":"hi"}]}}]}),
        %({"usageMetadata":{"promptTokenCount":3}}),
        %({"promptFeedback":{"blockReason":"SAFETY"}}),
        %({"error":{"code":400,"message":"bad"}}),
      ].each do |body|
        GeminiDecoder.new.classify(Crig::HttpClient::WireFrame.text(body))
          .kind.known?.should be_true
      end
    end

    it "reads a response id on its own as known metadata" do
      event = GeminiDecoder.new.classify(Crig::HttpClient::WireFrame.text(%({"responseId":"resp-1"})))

      event.kind.known?.should be_true
      event.known.as(Crig::Providers::Gemini::GenerateContentResponse).response_id.should eq("resp-1")
    end

    it "reads other valid JSON as unmodeled and broken JSON as corrupt" do
      GeminiDecoder.new.classify(Crig::HttpClient::WireFrame.text(%({"somethingElse":1})))
        .kind.unknown?.should be_true
      GeminiDecoder.new.classify(Crig::HttpClient::WireFrame.text("not json"))
        .kind.corrupt?.should be_true
      GeminiDecoder.new.classify(Crig::HttpClient::WireFrame.text("{}"))
        .kind.unknown?.should be_true
    end
  end

  describe "one reply, two transports" do
    # Bodies pasted from the committed cassettes the upstream cells name.
    cedar_unary = %({"candidates":[{"content":{"parts":[{"text":"cedar"}],"role":"model"},"finishReason":"STOP","index":0}],"modelVersion":"gemini-2.5-flash","responseId":"id_REDACTED_1","usageMetadata":{"candidatesTokenCount":2,"promptTokenCount":22,"totalTokenCount":24}})
    cedar_stream = %({"candidates":[{"content":{"parts":[{"text":"cedar"}],"role":"model"},"finishReason":"STOP","index":0}],"modelVersion":"gemini-2.5-flash","responseId":"id_REDACTED_1","usageMetadata":{"candidatesTokenCount":2,"promptTokenCount":22,"totalTokenCount":24}})

    it "folds a unary reply and a streamed one to the same answer" do
      buffered = gemini_unary(cedar_unary)
      streamed = gemini_stream([cedar_stream])

      buffered.choice.should eq(streamed.choice)
      buffered.usage.input_tokens.should eq(streamed.usage.input_tokens)
      buffered.usage.output_tokens.should eq(streamed.usage.output_tokens)
      buffered.usage.total_tokens.should eq(streamed.usage.total_tokens)
      buffered.finish_reason.try(&.kind).should eq(streamed.finish_reason.try(&.kind))
      buffered.model.should eq(streamed.model)
      gemini_texts(buffered).should eq(["cedar"])
      buffered.finish_reason.try(&.kind.stop?).should be_true
      buffered.usage.output_tokens.should eq(2)
      buffered.usage.total_tokens.should eq(24)
    end

    it "carries the normalized metadata the reply stated" do
      response = gemini_unary(%({"responseId":"resp-meta","modelVersion":"gemini-2.0-flash-001","candidates":[{"content":{"parts":[{"text":"hi"}],"role":"model"},"finishReason":"MAX_TOKENS"}]}))

      response.provider.should eq(Crig::Providers::Gemini::PROVIDER_NAME)
      response.model.should eq("gemini-2.0-flash-001")
      response.response_id.should eq("resp-meta")
      response.message_id.should be_nil
      response.finish_reason.try(&.kind.length?).should be_true
    end

    it "upgrades STOP to tool calls when the turn only called a tool" do
      response = gemini_unary(%({"responseId":"resp-tool","candidates":[{"content":{"parts":[{"functionCall":{"name":"get_weather","args":{"city":"Paris"}}}],"role":"model"},"finishReason":"STOP"}]}))

      response.finish_reason.try(&.kind.tool_calls?).should be_true
      response.model.should be_nil
    end

    it "folds cache and reasoning accounting into the usage" do
      response = gemini_unary(%({"responseId":"resp_1","candidates":[{"content":{"parts":[{"text":"answer"}],"role":"model"},"finishReason":"STOP","index":0}],"usageMetadata":{"promptTokenCount":40,"cachedContentTokenCount":20,"candidatesTokenCount":30,"totalTokenCount":92,"thoughtsTokenCount":10,"toolUsePromptTokenCount":12},"modelVersion":"gemini-2.0-flash-001"}))

      response.usage.input_tokens.should eq(52)
      response.usage.cached_input_tokens.should eq(20)
      response.usage.output_tokens.should eq(40)
      response.usage.reasoning_tokens.should eq(10)
      response.usage.tool_use_prompt_tokens.should eq(12)
      response.usage.total_tokens.should eq(92)
    end

    it "keeps an unknown finish reason parseable and verbatim" do
      response = gemini_unary(%({"responseId":"resp-future","candidates":[{"content":{"parts":[{"text":"hi"}],"role":"model"},"finishReason":"FINISH_REASON_FUTURE"}],"usageMetadata":{"promptTokenCount":3,"candidatesTokenCount":2,"totalTokenCount":5}}))

      gemini_texts(response).should eq(["hi"])
      response.usage.total_tokens.should eq(5)
      response.finish_reason.try(&.kind.other?).should be_true
      response.finish_reason.try(&.to_wire).should eq("FINISH_REASON_FUTURE")
    end
  end

  describe "reasoning and signatures" do
    it "preserves a thought signature on the reasoning it signed" do
      response = gemini_unary(%({"responseId":"resp_1","candidates":[{"content":{"parts":[{"text":"thinking text","thought":true,"thoughtSignature":"thought_sig_123"}],"role":"model"},"finishReason":"STOP","index":0}]}), GeminiWireSpec::THINKING_MODEL)

      reasoning = response.choice.first.reasoning.not_nil!
      reasoning.content.first.text.should eq("thinking text")
      reasoning.content.first.signature.should eq("thought_sig_123")
    end

    it "keeps a trailing thought signature on the part that carried it" do
      signed_unary = %({"candidates":[{"content":{"parts":[{"text":"289","thoughtSignature":"signature_REDACTED_1"}],"role":"model"},"finishReason":"STOP","index":0}],"modelVersion":"gemini-3-flash-preview","responseId":"id_REDACTED_1","usageMetadata":{"candidatesTokenCount":2,"promptTokenCount":14,"thoughtsTokenCount":43,"totalTokenCount":59}})
      signed_stream = %({"candidates":[{"content":{"parts":[{"text":"289"}],"role":"model"},"index":0}],"modelVersion":"gemini-3-flash-preview","responseId":"id_REDACTED_1","usageMetadata":{"candidatesTokenCount":3,"promptTokenCount":14,"thoughtsTokenCount":43,"totalTokenCount":60}})
      signed_tail = %({"candidates":[{"content":{"parts":[{"text":"","thoughtSignature":"signature_REDACTED_1"}],"role":"model"},"finishReason":"STOP","index":0}],"modelVersion":"gemini-3-flash-preview","responseId":"id_REDACTED_1","usageMetadata":{"candidatesTokenCount":3,"promptTokenCount":14,"thoughtsTokenCount":43,"totalTokenCount":60}})

      buffered = gemini_unary(signed_unary, GeminiWireSpec::THINKING_MODEL)
      streamed = gemini_stream([signed_stream, signed_tail], GeminiWireSpec::THINKING_MODEL)

      buffered.choice.size.should eq(1)
      Crig::Providers::Gemini.text_thought_signature(buffered.choice.first.text.not_nil!)
        .should eq("signature_REDACTED_1")

      # The streamed twin: the text it accumulated, then the signed empty part
      # the signature rode in on.
      gemini_texts(streamed).should eq(["289", ""])
      Crig::Providers::Gemini.text_thought_signature(streamed.choice.first.text.not_nil!)
        .should be_nil
      Crig::Providers::Gemini.text_thought_signature(streamed.choice[1].text.not_nil!)
        .should eq("signature_REDACTED_1")
      buffered.finish_reason.try(&.kind).should eq(streamed.finish_reason.try(&.kind))
    end

    it "keeps a signature on its own text part on that text on both transports" do
      body = %({"candidates":[{"content":{"parts":[{"text":"done","thoughtSignature":"signature_REDACTED_1"}],"role":"model"},"finishReason":"STOP","index":0}],"modelVersion":"gemini-3-flash-preview","responseId":"id_REDACTED_1","usageMetadata":{"candidatesTokenCount":1,"promptTokenCount":14,"thoughtsTokenCount":12,"totalTokenCount":27}})

      [gemini_unary(body, GeminiWireSpec::THINKING_MODEL),
       gemini_stream([body], GeminiWireSpec::THINKING_MODEL)].each do |response|
        response.choice.size.should eq(1)
        text = response.choice.first.text.not_nil!
        text.text.should eq("done")
        Crig::Providers::Gemini.text_thought_signature(text).should eq("signature_REDACTED_1")
      end
    end

    it "emits a signature-only thought block" do
      response = gemini_stream(
        [%({"candidates":[{"content":{"parts":[{"text":"","thought":true,"thoughtSignature":"sig-only"}],"role":"model"},"finishReason":"STOP"}],"usageMetadata":{"promptTokenCount":3,"candidatesTokenCount":1,"totalTokenCount":4}})],
        GeminiWireSpec::THINKING_MODEL,
      )

      reasoning = response.choice.first.reasoning.not_nil!
      reasoning.content.first.signature.should eq("sig-only")
      reasoning.content.first.text.should eq("")
    end
  end

  describe "parts in one document" do
    it "keeps answer parts distinct" do
      response = gemini_unary(%({"candidates":[{"content":{"parts":[{"text":"first"},{"text":"second"},{"text":"","thoughtSignature":"sig-9"}],"role":"model"},"finishReason":"STOP","index":0}],"modelVersion":"gemini-3-flash-preview","responseId":"r","usageMetadata":{"candidatesTokenCount":1,"promptTokenCount":1,"totalTokenCount":2}}), GeminiWireSpec::THINKING_MODEL)

      response.choice.size.should eq(3)
      gemini_texts(response).should eq(["first", "second", ""])
      Crig::Providers::Gemini.text_thought_signature(response.choice[0].text.not_nil!).should be_nil
      Crig::Providers::Gemini.text_thought_signature(response.choice[2].text.not_nil!)
        .should eq("sig-9")
    end

    it "survives an inline data part as raw content" do
      response = gemini_unary(%({"candidates":[{"content":{"parts":[{"inlineData":{"data":"iVBORw0KGgoAAAANSUhEUg==","mimeType":"image/png"}}],"role":"model"},"finishReason":"STOP","index":0}],"modelVersion":"gemini-2.5-flash-image","responseId":"id_REDACTED_1","usageMetadata":{"candidatesTokenCount":1290,"promptTokenCount":15,"totalTokenCount":1305}}), "gemini-2.5-flash-image")

      raw = response.choice.first.text.not_nil!.additional_params
        .try(&.as_h?).try(&.[Crig::Providers::Gemini::GEMINI_RAW_CONTENT_KEY])
      raw.should_not be_nil
      raw.not_nil!["inlineData"]["mimeType"].as_s.should eq("image/png")
      raw.not_nil!["inlineData"]["data"].as_s.should eq("iVBORw0KGgoAAAANSUhEUg==")
    end

    it "writes a whole function call with the provider's id" do
      response = gemini_unary(%({"candidates":[{"content":{"parts":[{"functionCall":{"name":"get_weather","args":{"city":"San Francisco"},"id":"call-weather"}}],"role":"model"},"finishReason":"STOP"}]}))

      call = response.choice.first.tool_call.not_nil!
      call.function.name.should eq("get_weather")
      call.function.arguments.should eq(JSON.parse(%({"city":"San Francisco"})))
      call.provider.try(&.call_id).should eq("call-weather")
    end

    it "issues an id for a call the provider sent without one" do
      response = gemini_unary(%({"candidates":[{"content":{"parts":[{"functionCall":{"name":"search","args":{"query":"rust"}}}],"role":"model"},"finishReason":"STOP"}]}))

      call = response.choice.first.tool_call.not_nil!
      call.provider.should be_nil
      call.id.should_not be_empty
      call.function.name.should eq("search")
    end
  end

  describe "the end of the reply" do
    it "yields the content, then the truncation, when no finish reason ever came" do
      stream = gemini_stream_items([GeminiWireSpec::CONTENT_CHUNK])

      texts, error = GeminiWireSpec.drain(stream)
      texts.should eq(["hi"])
      error.should_not be_nil
      error.not_nil!.truncated?.should be_true
      expect_raises(Crig::ProviderError) { stream.finish }
    end

    it "rejects a reply that ran to completion and delivered nothing" do
      error = expect_raises(Crig::ProviderError) do
        gemini_unary(%({"candidates":[{"finishReason":"STOP","index":0}],"usageMetadata":{"promptTokenCount":9}}))
      end

      error.message.not_nil!.should contain(Crig::Completion::EMPTY_RESPONSE_ERROR)
    end

    it "rejects a whole reply that named no finish reason" do
      error = expect_raises(Crig::ProviderError) do
        gemini_unary(%({"candidates":[],"usageMetadata":{"promptTokenCount":9}}))
      end

      error.truncated?.should be_true
    end

    it "legalizes an empty reply a truncating finish reason cut short" do
      ["MAX_TOKENS", "SAFETY"].each do |reason|
        body = %({"candidates":[{"finishReason":"#{reason}","index":0}],"usageMetadata":{"promptTokenCount":9,"candidatesTokenCount":32,"totalTokenCount":41}})
        response = gemini_unary(body)

        response.choice.should be_empty
        response.usage.output_tokens.should eq(32)
      end
    end

    it "updates the terminal metadata from an id-only frame" do
      stream = gemini_stream_items([
        GeminiWireSpec::CONTENT_CHUNK,
        GeminiWireSpec::TERMINAL_CHUNK,
        %({"responseId":"last-response"}),
      ])
      texts, error = GeminiWireSpec.drain(stream)
      error.should be_nil
      # Text chunks across frames extend one part, so the answer is one text;
      # the events still arrive one fragment at a time.
      texts.should eq(["hi", "!"])
      response = stream.finish
      gemini_texts(response).should eq(["hi!"])
      response.response_id.should eq("last-response")
    end

    it "ends the reply at a corrupt frame, before a later end" do
      stream = gemini_stream_items([GeminiWireSpec::CONTENT_CHUNK, "{not json", GeminiWireSpec::TERMINAL_CHUNK])

      texts, error = GeminiWireSpec.drain(stream)
      texts.should eq(["hi"])
      error.should_not be_nil
      expect_raises(Crig::ProviderError) { stream.finish }
    end
  end

  describe "in-band failures" do
    it "ends the stream at a tool-protocol finish reason, draining nothing later" do
      frames = [
        %({"candidates":[{"content":{"parts":[{"text":"hi"}],"role":"model"},"index":0}]}),
        %({"candidates":[{"finishReason":"MALFORMED_FUNCTION_CALL","finishMessage":"malformed function call","index":0}]}),
        %({"candidates":[{"content":{"parts":[{"text":"dead"}],"role":"model"},"index":0}]}),
        %({"someFutureField":{"x":1}}),
        %({"candidates":[{"content":{"parts":[],"role":"model"},"finishReason":"STOP","index":0}],"usageMetadata":{"promptTokenCount":1,"candidatesTokenCount":1,"totalTokenCount":2}}),
      ]
      stream = gemini_stream_items(frames)

      texts, error = GeminiWireSpec.drain(stream)
      texts.should eq(["hi"])
      error.should_not be_nil
      error.not_nil!.kind.response?.should be_true
      error.not_nil!.message.not_nil!.should contain("MALFORMED_FUNCTION_CALL")
      expect_raises(Crig::ProviderError) { stream.finish }
    end

    it "names the block reason and the ratings that explain it" do
      stream = gemini_stream_items([
        %({"promptFeedback":{"blockReason":"PROHIBITED_CONTENT","safetyRatings":[{"category":"HARM_CATEGORY_DANGEROUS_CONTENT","probability":"HIGH"}]},"usageMetadata":{"promptTokenCount":12,"totalTokenCount":12},"modelVersion":"gemini-2.5-flash","responseId":"abc123"}),
      ])

      _, error = GeminiWireSpec.drain(stream)
      failure = error.should_not be_nil
      failure.kind.provider_response?.should be_true
      failure.provider_response.try(&.refusal?).should be_true
      failure.provider_response.try(&.code).should eq("PROHIBITED_CONTENT")
      failure.retryable?.should be_false
      failure.message.not_nil!.should contain("blocked the prompt")
      failure.message.not_nil!.should contain("PROHIBITED_CONTENT")
      failure.message.not_nil!.should contain("HARM_CATEGORY_DANGEROUS_CONTENT")
      failure.message.not_nil!.should contain("HIGH")
    end

    it "recognizes a block chunk that carries no usage and ends the stream" do
      stream = gemini_stream_items([
        %({"promptFeedback":{"blockReason":"SAFETY"}}),
        %({"candidates":[{"content":{"parts":[{"text":"dead"}],"role":"model"},"finishReason":"STOP","index":0}]}),
      ])

      texts, error = GeminiWireSpec.drain(stream)
      texts.should be_empty
      failure = error.should_not be_nil
      failure.kind.provider_response?.should be_true
      failure.provider_response.try(&.refusal?).should be_true
      failure.message.not_nil!.should contain("SAFETY")
    end

    it "does not treat prompt feedback without a block reason as an error" do
      response = gemini_stream([
        %({"promptFeedback":{"safetyRatings":[{"category":"HARM_CATEGORY_HARASSMENT","probability":"NEGLIGIBLE"}]},"candidates":[{"content":{"parts":[{"text":"hi"}],"role":"model"},"index":0}]}),
        %({"candidates":[{"content":{"parts":[],"role":"model"},"finishReason":"STOP","index":0}],"usageMetadata":{"promptTokenCount":1,"candidatesTokenCount":1,"totalTokenCount":2}}),
      ])

      gemini_texts(response).should eq(["hi"])
    end

    it "keeps an unrecognized safety category in the block it explains" do
      stream = gemini_stream_items([
        %({"promptFeedback":{"blockReason":"OTHER","safetyRatings":[{"category":"HARM_CATEGORY_JAILBREAK","probability":"SOMEDAY"}]}}),
      ])

      _, error = GeminiWireSpec.drain(stream)
      failure = error.should_not be_nil
      failure.kind.provider_response?.should be_true
      failure.retryable?.should be_true
      failure.provider_response.try(&.code).should eq("OTHER")
      failure.message.not_nil!.should contain("block_reason=OTHER")
      failure.message.not_nil!.should contain("HARM_CATEGORY_JAILBREAK=SOMEDAY")
    end

    it "classifies an in-band HTTP code as the unary reply would" do
      [400, 401, 404, 429, 500, 503].each do |code|
        body = %({"error":{"code":#{code},"message":"Keep CASE","status":"VERDICT"}})
        stream = gemini_stream_items([body])

        _, error = GeminiWireSpec.drain(stream)
        failure = error.should_not be_nil
        unary = Crig::ProviderError.from_http_response(code, body)

        failure.kind.should eq(unary.kind)
        failure.provider_response_status.should eq(unary.provider_response_status)
        failure.retryable?.should eq(unary.retryable?)
        failure.provider_response_body.should eq(body)
      end
    end

    it "does not invent a status for an opaque or non-error code" do
      [
        %({"error":{"code":null,"message":"unknown"}}),
        %({"error":{"code":"503","message":"unknown"}}),
        %({"error":{"code":14,"message":"unknown"}}),
        %({"error":{"code":-1,"message":"unknown"}}),
        %({"error":{"code":200,"message":"unknown"}}),
        %({"error":{"code":700,"message":"unknown"}}),
        %({"error":{"code":65536,"message":"unknown"}}),
      ].each do |body|
        stream = gemini_stream_items([body])

        _, error = GeminiWireSpec.drain(stream)
        failure = error.should_not be_nil
        failure.kind.provider_response?.should be_true
        failure.provider_response_status.should be_nil
        failure.retryable?.should be_false
        failure.provider_response_body.should eq(body)
      end
    end

    it "classifies every block reason the same on the stream as unary" do
      {"SAFETY" => false, "BLOCKLIST" => false, "PROHIBITED_CONTENT" => false,
       "OTHER" => true, "SOMETHING_NEW" => true}.each do |reason, retryable|
        stream = gemini_stream_items([%({"promptFeedback":{"blockReason":"#{reason}"}})])

        _, error = GeminiWireSpec.drain(stream)
        failure = error.should_not be_nil
        failure.retryable?.should eq(retryable)
        failure.provider_response.try(&.refusal?).should eq(!retryable)
        failure.message.not_nil!.should contain("block_reason=#{reason}")
        expect_raises(Crig::ProviderError) { stream.finish }
      end
    end
  end
end
