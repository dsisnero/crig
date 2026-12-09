require "../../spec_helper"

# The `Traced` fold (upstream `operation::Traced`, #2390): a modality
# operation's response is recorded on the call's canonical span, and the fold
# still returns exactly what the inner fold produced.
private alias CrigOperation = Crig::Operation
private alias CrigWire = Crig::Wire

private def traced_descriptor(model : String? = "wire-model") : CrigWire::Descriptor
  CrigWire::Descriptor.new("wire").model(model)
end

private def traced_reply : CrigWire::Reply
  CrigWire::Reply.new(provider: "wire", provider_request_id: "req-1")
end

private def traced_embedding_response(
  model : String? = "embed-model",
  response_id : String? = "resp-1",
) : Crig::Embeddings::EmbeddingResponse
  Crig::Embeddings::EmbeddingResponse.new(
    [Crig::Embeddings::Embedding.new("", [0.5])],
    usage: Crig::Completion::Usage.new(input_tokens: 3, output_tokens: 0),
    model: model,
    response_id: response_id,
  )
end

describe Crig::Operation::Traced do
  it "records an embedding response's identity and usage on the call's span" do
    response = nil
    subscriber = with_span_capture do |_capture|
      call = CrigWire::Call.new(traced_descriptor, CrigWire::Mode::Unary)
      fold = CrigOperation::Embedding.new.fold(["doc"], call)
      response = fold.finish(traced_embedding_response, traced_reply)
    end

    subscriber.records.should contain({"embeddings", "gen_ai.response.id", "resp-1"})
    subscriber.records.should contain({"embeddings", "gen_ai.response.model", "embed-model"})
    subscriber.records.should contain({"embeddings", "gen_ai.usage.input_tokens", "3"})
    # A reported zero is recorded; a counter the provider did not report is
    # not.
    subscriber.records.should contain({"embeddings", "gen_ai.usage.output_tokens", "0"})
    subscriber.records.any? { |(_, field, _)| field == "gen_ai.usage.reasoning_tokens" }.should be_false
    response.not_nil!.embeddings.size.should eq(1)
  end

  it "leaves a field the provider did not report unset" do
    subscriber = with_span_capture do |_capture|
      call = CrigWire::Call.new(traced_descriptor, CrigWire::Mode::Unary)
      fold = CrigOperation::Embedding.new.fold(["doc"], call)
      fold.finish(
        traced_embedding_response(model: nil, response_id: nil),
        traced_reply,
      )
    end

    subscriber.records.any? { |(_, field, _)| field == "gen_ai.response.id" }.should be_false
    subscriber.records.any? { |(_, field, _)| field == "gen_ai.response.model" }.should be_false
    subscriber.records.should contain({"embeddings", "gen_ai.usage.input_tokens", "3"})
  end

  it "records a rerank response on the rerank span" do
    subscriber = with_span_capture do |_capture|
      call = CrigWire::Call.new(traced_descriptor, CrigWire::Mode::Unary)
      fold = CrigOperation::Rerank.new.fold(
        CrigOperation::RerankRequest.new("q", ["a", "b"]),
        call,
      )
      fold.finish(
        Crig::RerankResponse.new(
          [Crig::RerankResult.new(1, 0.9)],
          model: "rerank-model",
          response_id: "rerank-resp",
          usage: Crig::Completion::Usage.new(input_tokens: 12),
        ),
        traced_reply,
      )
    end

    subscriber.records.should contain({"rerank", "gen_ai.response.id", "rerank-resp"})
    subscriber.records.should contain({"rerank", "gen_ai.response.model", "rerank-model"})
    subscriber.records.should contain({"rerank", "gen_ai.usage.input_tokens", "12"})
  end

  # A completion's span names the one operation in both modes; the delivery
  # mode is what distinguishes them, as `gen_ai.request.stream` (#2724).
  it "names a completion's span chat and records the delivery mode beside the folded reply" do
    {CrigWire::Mode::Unary => "false", CrigWire::Mode::Streaming => "true"}.each do |mode, streaming|
      subscriber = with_span_capture do |_capture|
        call = CrigWire::Call.new(traced_descriptor("wire-model"), mode)
        request = Crig::Completion::Request::CompletionRequest.new(
          [Crig::Completion::Message.user("hi")],
        )
        fold = CrigOperation::Completion.new.fold(request, call)
        fold.finish(
          CrigOperation::Finish.new(
            usage: Crig::Completion::Usage.new(input_tokens: 7, output_tokens: 2),
            response_id: "chat-resp",
            model: "chat-model",
          ),
          traced_reply,
        )
      end

      subscriber.records.should contain({"chat", "gen_ai.request.stream", streaming})
      subscriber.records.should contain({"chat", "gen_ai.response.id", "chat-resp"})
      subscriber.records.should contain({"chat", "gen_ai.response.model", "chat-model"})
      subscriber.records.should contain({"chat", "gen_ai.usage.input_tokens", "7"})
    end
  end

  it "records the reply's own id as the response id" do
    subscriber = with_span_capture do |_capture|
      call = CrigWire::Call.new(traced_descriptor, CrigWire::Mode::Unary)
      request = Crig::Completion::Request::CompletionRequest.new(
        [Crig::Completion::Message.user("hi")],
      )
      fold = CrigOperation::Completion.new.fold(request, call)
      fold.finish(
        CrigOperation::Finish.new(response_id: "msg-1", model: "chat-model"),
        traced_reply,
      )
    end

    subscriber.records.should contain({"chat", "gen_ai.response.id", "msg-1"})
  end

  it "records a request's opted-in system instructions on the completion span" do
    subscriber = with_span_capture do |_capture|
      call = CrigWire::Call.new(traced_descriptor, CrigWire::Mode::Unary)
      request = Crig::Completion::Request::CompletionRequest.new(
        [Crig::Completion::Message.system("Follow policy"), Crig::Completion::Message.user("hi")],
        record_telemetry_content: true,
      )
      CrigOperation::Completion.new.fold(request, call)
    end

    initial = SpanCaptureSubscriber.initial_values(subscriber.spans.first[0])
    initial["gen_ai.system_instructions"].should eq(
      %([{"type":"text","content":"Follow policy"}])
    )
  end

  it "leaves system instructions off a completion span that did not opt in" do
    subscriber = with_span_capture do |_capture|
      call = CrigWire::Call.new(traced_descriptor, CrigWire::Mode::Unary)
      request = Crig::Completion::Request::CompletionRequest.new(
        [Crig::Completion::Message.system("Follow policy"), Crig::Completion::Message.user("hi")],
      )
      CrigOperation::Completion.new.fold(request, call)
    end

    initial = SpanCaptureSubscriber.initial_values(subscriber.spans.first[0])
    initial.has_key?("gen_ai.system_instructions").should be_false
  end
  it "does not change what the inner fold returns" do
    response = nil
    with_span_capture do |_capture|
      call = CrigWire::Call.new(traced_descriptor, CrigWire::Mode::Unary)
      fold = CrigOperation::Embedding.new.fold(["doc"], call)
      response = fold.finish(traced_embedding_response, traced_reply)
    end

    result = response.not_nil!
    result.provider.should eq("wire")
    result.provider_request_id.should eq("req-1")
    result.model.should eq("embed-model")
    result.response_id.should eq("resp-1")
    result.embeddings.first.document.should eq("doc")
  end
end
