require "../../spec_helper"

# A completion model as a handler, characterized from the pinned source
# (`serve::adapters::ModelAdapter<Completion>`, `crates/rig-core/src/serve/
# adapters.rs`, #2538). Every cell names the upstream operation it pins:
#
# - `descriptor()`: key `model:<label>`, family `Completion { model,
#   capabilities }`, `layers: vec![]`;
# - `serve()` for `EffectKind::Completion { stream: false }`: `model.call` or
#   `call_observed` wrapped in `Outcome::Completion`, and a failure as
#   `Reply::Outcome(Err(ErrorReport::from(..)))`;
# - `serve()` for `stream: true`: `model.stream`/`stream_observed` relayed, and
#   an opening failure as the unary `Reply::Outcome(Err(..))`;
# - `serve()` for any other family: `wrong_family(EffectFamily::Completion, ..)`
#   — kind `HandlerUnavailable`, message ``a completion handler cannot serve a
#   `<name>` effect``;
# - `dispatch.adapter_context()`: the one thing an adapter hands the driver, so
#   the attempt is observed under it.
private alias ServeAdapter = Crig::Serve::CompletionModelAdapter
private alias ServeDispatch = Crig::Serve::Dispatch
private alias ServeId = Crig::Effect::EffectId
private alias ServeKind = Crig::Effect::EffectKind
private alias ServeRelayed = Crig::Streaming::Relayed

private def adapter_request : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("ping")],
  )
end

private def adapter_reply_body : Bytes
  (%({"id":"chatcmpl-1","object":"chat.completion","model":"gpt-4.1-nano",) +
    %("choices":[{"index":0,"message":{"role":"assistant","content":"pong"},) +
    %("finish_reason":"stop"}],"usage":{"prompt_tokens":3,"completion_tokens":1,"total_tokens":4}})).to_slice
end

private def adapter_stream_chunks : Array(Bytes)
  [
    %(data: {"id":"c1","object":"chat.completion.chunk","model":"gpt-4.1-nano",) +
      %("choices":[{"index":0,"delta":{"role":"assistant","content":"po"}}]}\n\n),
    %(data: {"id":"c1","object":"chat.completion.chunk","model":"gpt-4.1-nano",) +
      %("choices":[{"index":0,"delta":{"content":"ng"},"finish_reason":"stop"}]}\n\n),
    %(data: [DONE]\n\n),
  ].map(&.to_slice)
end

# A completion adapter over the spec wire, whose streamed reply is the spec's own
# frames. The adapter's streaming path is transport-agnostic — it asks the model
# for a relay — and the HTTP transport's streaming is covered by
# `spec/crig/providers/openai/wire/chat_wire_transport_spec.cr`, while the erased
# model's is `spec/crig/driver/dyn_model_spec.cr`. The reply wraps that relay in
# `Streaming::RelayStream` (see `reply_spec.cr` and
# `plans/parity/reference/porting-gotchas.md`); this file pins the adapter's own
# contract, `serve::adapters::ModelAdapter<Completion>` in the pinned source.
private def streaming_completion_adapter(*frames : String) : ServeAdapter
  model = Crig::Driver::Model.new(
    CompletionSpecWire.new,
    WireSpecStreamTransport.new(stream_frames(*frames)),
  ).erase
  ServeAdapter.new(Crig::Completion::ModelRef.from("completion-spec"), model)
end

# A completion adapter over the OpenAI chat wire, which answers the canned reply.
private def completion_adapter(client : HttpTransportSpecClient, label : String = "gpt-4.1-nano") : ServeAdapter
  model = Crig::Driver::Model.new(
    chat_wire_config.chat("gpt-4.1-nano"),
    Crig::Driver::HttpTransport.new(client),
  ).erase
  ServeAdapter.new(Crig::Completion::ModelRef.from(label), model)
end

private def adapter_dispatch(streaming : Bool = false) : ServeDispatch
  ServeDispatch.new(ServeId.from_raw(1_u64), streaming)
end

private def adapter_text(answer : Crig::Effect::Outcome | Crig::ErrorReport) : String
  response = answer.as(Crig::Effect::Outcome).completion
  raise "expected a completion outcome" unless response
  response.choice.compact_map { |part| part.kind.text? ? part.text.try(&.text) : nil }.join
end

describe Crig::Serve::CompletionModelAdapter do
  # upstream `descriptor()`
  it "advertises the model it wraps" do
    client = HttpTransportSpecClient.new(body: adapter_reply_body)
    model = Crig::Driver::Model.new(
      chat_wire_config.chat("gpt-4.1-nano"),
      Crig::Driver::HttpTransport.new(client),
    ).erase
    adapter = ServeAdapter.new(Crig::Completion::ModelRef.from("gpt-4.1-nano"), model)

    descriptor = adapter.descriptor
    descriptor.key.as_str.should eq("model:gpt-4.1-nano")
    descriptor.family.kind.completion?.should be_true
    descriptor.family.model_ref.try(&.as_str).should eq("gpt-4.1-nano")
    # The capability snapshot is the one the model reports, not a guess.
    descriptor.family.capabilities.should eq(model.capabilities.completion)
    descriptor.layers.should be_empty
  end

  # upstream `serve()`'s `stream: false` arm
  it "answers a unary completion dispatch with the model's erased answer" do
    client = HttpTransportSpecClient.new(body: adapter_reply_body)
    adapter = completion_adapter(client)

    reply = adapter.serve(ServeKind.completion(adapter_request, false), adapter_dispatch)

    reply.stream?.should be_false
    adapter_text(reply.into_outcome).should eq("pong")
    client.unary_requests.size.should eq(1)
  end

  # upstream `serve()`'s `stream: true` arm
  it "answers a streaming completion dispatch with the model's relay" do
    adapter = streaming_completion_adapter("start", "po", "ng", "end")

    reply = adapter.serve(ServeKind.completion(adapter_request, true), adapter_dispatch(true))

    reply.stream?.should be_true
    items = reply.into_stream.to_a
    items.last.kind.done?.should be_true
    response = items.last.response
    adapter_text(Crig::Effect::Outcome.completion(
      response.as(Crig::Completion::CompletionResponse(JSON::Any)),
    )).should eq("pong")
    # The text arrived as fragments of the relay, not as one folded answer.
    items.count { |item| item.kind.item? }.should be > 1
  end

  # upstream `serve()`'s catch-all arm + `wrong_family`
  it "refuses an effect of another family" do
    adapter = completion_adapter(HttpTransportSpecClient.new(body: adapter_reply_body))

    reply = adapter.serve(ServeKind.custom("other", JSON.parse(%(null))), adapter_dispatch)

    report = reply.into_outcome.as(Crig::ErrorReport)
    report.kind.should eq(Crig::ErrorKind::HandlerUnavailable)
    report.message.should eq("a completion handler cannot serve a `other` effect")
  end

  # upstream `Reply::Outcome(result.map_err(ErrorReport::from))`
  it "answers a rejected request with the report the model failed with" do
    body = %({"error":{"message":"bad key"}})
    client = HttpTransportSpecClient.new(body: body.to_slice, status: 401)
    adapter = completion_adapter(client)

    reply = adapter.serve(ServeKind.completion(adapter_request, false), adapter_dispatch)

    report = reply.into_outcome.as(Crig::ErrorReport)
    report.kind.should eq(Crig::ErrorKind::ProviderResponse)
    report.provider_response_status.should eq(401)
  end

  # upstream `dispatch.adapter_context()` handed to `call_observed`: the adapter
  # passes the context to the driver instead of dropping it. The model watches
  # through an observing transport, which is where the port decides that an
  # attempt is recorded (upstream decides per call).
  it "observes the attempt under the dispatch's provider context" do
    client = HttpTransportSpecClient.new(body: adapter_reply_body)
    model = Crig::Driver::Model.new(
      chat_wire_config.chat("gpt-4.1-nano"),
      Crig::Observe::ObservingTransport.new(Crig::Driver::HttpTransport.new(client)),
    ).erase
    adapter = ServeAdapter.new(Crig::Completion::ModelRef.from("gpt-4.1-nano"), model)
    log = Crig::Observe::ObservationLog.new
    context = Crig::Observe::AdapterContext.new(
      log,
      Crig::Observe::Subject.scoped("run-1"),
      "adapter-call",
    )

    reply = adapter.serve(
      ServeKind.completion(adapter_request, false),
      adapter_dispatch.with_adapter_context(context),
    )
    adapter_text(reply.into_outcome).should eq("pong")

    observations = log.trace.observations
    observations.should_not be_empty
    observations.each do |observation|
      action = observation.action
      action.kind.adapter?.should be_true
      action.adapter.as(Crig::Observe::AdapterObservation).operation.should eq("adapter-call")
    end
  end
end
