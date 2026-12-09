require "../../spec_helper"

# The observing transport (upstream `AdapterSlot`/`AdapterAttempt` over
# `driver::HttpTransport`, #2502): each read reply becomes an attempt that
# names its declared route, carries its status and request id, projects every
# framed payload through the wire's projector, and records where a failure was
# read.
private alias JevObserve = Crig::Observe
private alias JevWire = Crig::Wire
private alias JevFrame = Crig::HttpClient::WireFrame

private class ObserveSpecOp < JevWire::Operation
  alias Request = String
  alias Event = String
  alias End = String
  alias Response = String
  alias Fold = Crig::Operation::Whole(ObserveSpecOp)

  def fold(_request : Request, _call : JevWire::Call) : Fold
    Fold.new
  end
end

private alias ObserveSpecOut = JevWire::Out(
  ObserveSpecOp,
  String,
  String,
  Crig::Operation::Whole(ObserveSpecOp),
)

private class ObserveSpecDecoder < JevWire::Decoder(
  ObserveSpecOp,
  String,
  JevFrame,
  ObserveSpecOut,
)
  def classify(frame : JevFrame) : JevWire::WireEvent(String)
    JevWire::WireEvent(String).known(frame.as_str)
  end

  def decode(event : String, writer : ObserveSpecOut) : JevWire::Flow
    if event.includes?("done")
      writer.end(event)
      JevWire::Flow::Ended
    else
      JevWire::Flow::More
    end
  end
end

private class ObserveSpecWire
  include JevWire::Wire

  alias Op = ObserveSpecOp
  alias Frame = JevFrame

  include JevWire::Document::Reassembling(Frame)

  # The spec wire's reply carries the transport's document and nothing
  # rebuilt (a completion wire states its own reassembler).
  def reassembler : JevWire::Document::Reassemble(Frame)
    JevWire::Document::Unreassembled(Frame).new
  end

  alias Payload = JevWire::Encoded

  def initialize(
    @route : String? = nil,
    @projection : Proc(Bytes, JevObserve::ObservationSink, Nil)? = nil,
    @analysis_only : Proc(JevFrame, Bool)? = nil,
    @resource : String = "https://observe.invalid/v1/things/42",
    @authorization : String? = nil,
  )
  end

  def describe : JevWire::Descriptor
    JevWire::Descriptor.new("observe").model("observe-1")
  end

  def encode(_request : Op::Request, _mode : JevWire::Mode) : Payload
    request = HTTP::Request.new("POST", @resource)
    request.headers["Authorization"] = @authorization.not_nil! if @authorization
    encoded = JevWire::Encoded.new(
      request,
      Crig::HttpClient::Framing::Whole,
    )
    if route = @route
      encoded = encoded.with_route(route)
    end
    if projection = @projection
      encoded = encoded.with_projection(projection)
    end
    if analysis_only = @analysis_only
      encoded = encoded.with_analysis_only(analysis_only)
    end
    encoded
  end

  def decoder : ObserveSpecDecoder
    ObserveSpecDecoder.new
  end
end

# The transport under observation: ready frames, or a failure that still
# carries the provider's reply.
private class ObserveSpecInner
  include JevWire::Transport

  def initialize(
    @frames : Array(JevFrame) = [] of JevFrame,
    @status : Int32? = 200,
    @request_id : String? = "req-1",
    @failure : Crig::ProviderError? = nil,
    @headers : HTTP::Headers? = nil,
  )
  end

  def send(
    _payload : JevWire::Encoded,
    _exchange : JevWire::Exchange,
  ) : JevWire::Opening(JevFrame)
    if failure = @failure
      JevWire::Opening(JevFrame).failed(failure)
    else
      opened = JevWire::Opened(JevFrame).new(
        @frames,
        request_id: @request_id,
        status: @status,
      )
      opened = opened.with_http(@status.not_nil!, @headers.not_nil!) if @headers
      JevWire::Opening(JevFrame).ready(opened)
    end
  end
end

# Reads usage and a model off each payload, scrubbing the text it forwards.
private def observe_projection : Proc(Bytes, JevObserve::ObservationSink, Nil)
  ->(payload : Bytes, sink : JevObserve::ObservationSink) do
    value = begin
      JSON.parse(String.new(payload))
    rescue JSON::ParseException
      nil
    end

    if value
      if output = value["usage"]?.try(&.["output_tokens"]?).try(&.as_i?)
        sink.emit(
          JevObserve::AdapterEvent.usage(
            JevObserve::AdapterUsage.new(output_tokens: output.to_u64)
          )
        )
      end
      model = value["model"]?.try(&.as_s?) || "observe-1"
      sink.provider(JevObserve::AdapterVerdict.new(model: sink.scrub(model)))
    end
  end
end

private def observe_model(
  transport : JevObserve::ObservingTransport(ObserveSpecInner),
  wire : ObserveSpecWire = ObserveSpecWire.new,
) : String
  Crig::Driver::Model.new(wire, transport).call("request")
end

describe Crig::Observe::ObservingTransport do
  it "projects every framed payload into one attempt" do
    inner = ObserveSpecInner.new([
      JevFrame.text(%({"usage":{"output_tokens":3},"model":"echo-1"})),
      JevFrame.text(%({"done":true})),
    ])
    transport = JevObserve::ObservingTransport.new(inner)

    response = observe_model(
      transport,
      ObserveSpecWire.new(projection: observe_projection),
    )

    response.should eq(%({"done":true}))
    transport.attempts.size.should eq(1)

    attempt = transport.attempts.first
    attempt.method.should eq("POST")
    # No declared route: the concrete path groups the attempt.
    attempt.route.should eq("/v1/things/42")
    attempt.status.should eq(200)
    attempt.request_id.should eq("req-1")
    attempt.frames.should eq(2)

    usage = attempt.events.find(&.kind.usage?).not_nil!
    usage.usage.not_nil!.output_tokens.should eq(3)

    providers = attempt.events.select(&.kind.provider?)
    providers.size.should eq(2)
    providers.first.verdict.not_nil!.model.should eq("echo-1")
  end

  it "groups attempts under the wire's declared route" do
    inner = ObserveSpecInner.new([JevFrame.text(%({"done":true}))])
    transport = JevObserve::ObservingTransport.new(inner)

    observe_model(
      transport,
      ObserveSpecWire.new(route: "/v1/things/{id}", projection: observe_projection),
    )

    transport.attempts.first.route.should eq("/v1/things/{id}")
  end

  it "projects analysis-only frames without advancing the frame position" do
    ping = JevFrame.text(%({"done":true,"model":"ping"}))
    inner = ObserveSpecInner.new([JevFrame.text(%({"model":"echo-1"})), ping])
    transport = JevObserve::ObservingTransport.new(inner)

    observe_model(
      transport,
      ObserveSpecWire.new(
        projection: observe_projection,
        analysis_only: ->(frame : JevFrame) { frame.as_str.includes?("ping") },
      ),
    )

    attempt = transport.attempts.first
    attempt.frames.should eq(1)
    attempt.events.select(&.kind.provider?).size.should eq(2)
  end

  it "projects the reply a failed call failed on" do
    failure = Crig::ProviderError.from_http_response(400, %({"usage":{"output_tokens":0}}))
    inner = ObserveSpecInner.new(failure: failure)
    transport = JevObserve::ObservingTransport.new(inner)
    wire = ObserveSpecWire.new(projection: observe_projection)

    expect_raises(Crig::ProviderError) do
      Crig::Driver::Model.new(wire, transport).call("request")
    end

    attempt = transport.attempts.first
    # The failure still states the status it arrived under (upstream
    # `AdapterSlot::fail` records the response boundary before the ending).
    attempt.status.should eq(400)
    attempt.boundary.should eq(JevObserve::AdapterErrorBoundary::ProviderResponse)

    usage = attempt.events.find(&.kind.usage?).not_nil!
    usage.usage.not_nil!.output_tokens.should eq(0)
  end

  it "scrubs the text a projector forwards" do
    inner = ObserveSpecInner.new([JevFrame.text(%({"done":true}))])
    transport = JevObserve::ObservingTransport.new(inner, ["secret-token"])
    projection = ->(payload : Bytes, sink : JevObserve::ObservationSink) do
      sink.provider(JevObserve::AdapterVerdict.new(model: sink.scrub("secret-token")))
    end

    observe_model(transport, ObserveSpecWire.new(projection: projection))

    model = transport.attempts.first.events.first.verdict.not_nil!.model
    model.should eq("[redacted]")
  end

  it "carries a response id from an id-only payload to the next verdict" do
    inner = ObserveSpecInner.new([JevFrame.text(%({"done":true}))])
    transport = JevObserve::ObservingTransport.new(inner)
    projection = ->(payload : Bytes, sink : JevObserve::ObservationSink) do
      sink.provider(JevObserve::AdapterVerdict.new, response_id: "resp-9")
      sink.provider(JevObserve::AdapterVerdict.new(model: "echo-1"))
    end

    observe_model(transport, ObserveSpecWire.new(projection: projection))

    events = transport.attempts.first.events
    # An ID-only payload does not manufacture a verdict event of its own.
    events.size.should eq(1)
    events.first.kind.provider?.should be_true
    events.first.response_id.should eq("resp-9")
  end

  it "records no facts when the wire projects nothing" do
    inner = ObserveSpecInner.new([JevFrame.text(%({"done":true}))])
    transport = JevObserve::ObservingTransport.new(inner)

    observe_model(transport)

    attempt = transport.attempts.first
    attempt.events.should be_empty
    attempt.frames.should eq(1)
  end

  it "records no attempt for a reply that is never read" do
    inner = ObserveSpecInner.new([JevFrame.text(%({"done":true}))])
    transport = JevObserve::ObservingTransport.new(inner)
    opening = transport.send(
      ObserveSpecWire.new.encode("request", JevWire::Mode::Unary),
      JevWire::Exchange.new(JevWire::Mode::Unary),
    )

    transport.attempts.should be_empty

    opening.open
    transport.attempts.size.should eq(1)
  end

  # A reply's headers are analysis, not semantics: only a fixed set of names is
  # kept, each value scrubbed, so a cookie or an arbitrary `x-*` header never
  # reaches a trace (upstream `provider_metadata_and_headers_are_scrubbed...`).
  it "keeps the reply's allowlisted headers, scrubbed, on an unobserved send" do
    reply = HTTP::Headers{
      "Retry-After"              => "2",
      "X-Request-Id"             => "secret-token",
      "X-RateLimit-Reset-Tokens" => "x" * 4096,
      "Set-Cookie"               => "secret-token",
      "Authorization"            => "secret-token",
    }
    inner = ObserveSpecInner.new([JevFrame.text(%({"done":true}))], headers: reply)
    transport = JevObserve::ObservingTransport.new(inner)

    # The secret is the request's own credential, echoed back in a header: a
    # reply's allowlisted header cannot be read without the send.
    observe_model(transport, ObserveSpecWire.new(authorization: "Bearer secret-token"))

    transport.attempts.first.headers.not_nil!.should eq({
      "retry-after"              => "2",
      "x-request-id"             => "[redacted]",
      "x-ratelimit-reset-tokens" => "[truncated]",
    })
  end

  it "publishes the reply's allowlisted headers as the response fact's analysis" do
    reply = HTTP::Headers{"Retry-After" => "2", "X-Request-Id" => "secret-token"}
    inner = ObserveSpecInner.new([JevFrame.text(%({"done":true}))], headers: reply)
    transport = JevObserve::ObservingTransport.new(inner)
    log = JevObserve::ObservationLog.new
    context = JevObserve::AdapterContext.new(log, JevObserve::Subject.scoped("run-1"), "call-1")

    Crig::Driver::Model.new(ObserveSpecWire.new(projection: observe_projection, authorization: "Bearer secret-token"), transport)
      .call_observed("request", context)

    response = adapter_facts(log).find { |fact| fact.event.kind.response? }.not_nil!
    response.analysis.try(&.headers).should eq({
      "retry-after"  => "2",
      "x-request-id" => "[redacted]",
    })
    transport.attempts.should be_empty
  end

  # The credentials a request carried are its own: the transport harvests them,
  # so a projector that forwards one is scrubbed without being told the secret.
  it "scrubs the credentials the request itself carried" do
    inner = ObserveSpecInner.new([JevFrame.text(%({"done":true}))])
    transport = JevObserve::ObservingTransport.new(inner)
    log = JevObserve::ObservationLog.new
    context = JevObserve::AdapterContext.new(log, JevObserve::Subject.scoped("run-1"), "call-1")
    wire = ObserveSpecWire.new(
      resource: "https://observe.invalid/v1/things/42?key=query-secret",
      authorization: "Bearer header-secret",
      projection: ->(_payload : Bytes, sink : JevObserve::ObservationSink) do
        sink.provider(JevObserve::AdapterVerdict.new(model: sink.scrub("header-secret")))
        sink.provider(JevObserve::AdapterVerdict.new(detail: sink.scrub("query-secret")))
      end,
    )

    Crig::Driver::Model.new(wire, transport).call_observed("request", context)

    verdicts = adapter_facts(log).select(&.event.kind.provider?).compact_map(&.event.verdict)
    verdicts.map(&.model).should eq(["[redacted]", nil])
    verdicts.last.detail.should eq("[redacted]")
    log.trace.to_json.should_not contain("header-secret")
    log.trace.to_json.should_not contain("query-secret")
  end

  it "records a failed reply's status and allowlisted headers" do
    reply = HTTP::Headers{"Retry-After" => "2", "X-Request-Id" => "secret-token"}
    failure = Crig::ProviderError.from_http_response(429, %({"usage":{"output_tokens":1}}))
      .with_response_headers(reply)
    inner = ObserveSpecInner.new(failure: failure)
    transport = JevObserve::ObservingTransport.new(inner)
    log = JevObserve::ObservationLog.new
    context = JevObserve::AdapterContext.new(log, JevObserve::Subject.scoped("run-1"), "call-1")

    expect_raises(Crig::ProviderError) do
      Crig::Driver::Model.new(
        ObserveSpecWire.new(projection: observe_projection, authorization: "Bearer secret-token"),
        transport,
      ).call_observed("request", context)
    end

    facts = adapter_facts(log)
    response = facts.find { |fact| fact.event.kind.response? }.not_nil!
    response.event.http_status.should eq(429)
    response.analysis.try(&.headers).should eq({
      "retry-after"  => "2",
      "x-request-id" => "[redacted]",
    })
    # The failure is still reported, and the body it carried was projected.
    facts.last.event.ending.not_nil!.kind.error?.should be_true
    facts.any? { |fact| fact.event.kind.usage? }.should be_true
  end
end

# The adapter facts a log holds, in order.
private def adapter_facts(log : JevObserve::ObservationLog) : Array(JevObserve::AdapterObservation)
  log.trace.observations.map do |observation|
    action = observation.action
    raise "not an adapter fact" unless action.kind.adapter?

    action.adapter.as(JevObserve::AdapterObservation)
  end
end
