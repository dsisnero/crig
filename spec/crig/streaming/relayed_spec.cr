require "../../spec_helper"

# A completion stream relayed over a bus (ported from `streaming/tests.rs`,
# upstream #2538): the relay carries its origin's items and then the response
# the origin folded, a relay cut short is truncated, and a relayed error keeps
# its class. Crystal's stream is a pull reading, so where upstream yields an
# error item the relay raises instead (documented divergence).
private def relay_origin(*frames : String)
  transport = WireSpecStreamTransport.new(stream_frames(*frames))
  Crig::Driver::Model.new(CompletionSpecWire.new, transport).stream(
    Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("hi")],
    )
  )
end

private def relay_text(response : Crig::Completion::CompletionResponse(JSON::Any)) : String
  response.choice.compact_map { |part| part.kind.text? ? part.text.try(&.text) : nil }.join
end

describe Crig::Streaming::RelayedStream do
  it "finishes a relayed stream with the origin's response" do
    origin = relay_origin("start", "relayed", "end")
    relayed = Crig::Streaming::RelayedStream.relay("mock", origin.into_relay)

    texts = [] of String
    while item = relayed.next_item
      if text = item.event.try(&.text)
        texts << text
      end
    end
    texts.should eq(["relayed"])

    response = relayed.finish
    relay_text(response).should eq("relayed")
    response.usage.total_tokens.should eq(3)
    response.provider.should eq("completion-spec")
    response.origin.response_id.should eq("msg_1")

    # The origin's response stands once it arrived.
    relay_text(relayed.partial).should eq("relayed")
    relayed.finish.provider.should eq("completion-spec")
  end

  it "truncates a relay the origin cut short" do
    origin = relay_origin("start", "cut")
    events = origin.into_relay.select { |relayed| relayed.kind.origin? || relayed.kind.item? }
    relayed = Crig::Streaming::RelayedStream.relay("mock", events)

    error = expect_raises(Crig::ProviderError) do
      while relayed.next_item
      end
    end
    error.truncated?.should be_true
    error.kind.should eq(Crig::ErrorKind::Response)
    error.retryable?.should be_true
    expect_raises(Crig::ProviderError) { relayed.finish }.truncated?.should be_true
  end

  it "keeps a relayed error's class" do
    origin = relay_origin("start", "boom")
    relayed = Crig::Streaming::RelayedStream.relay("mock", origin.into_relay)

    expect_raises(WireSpecStreamFailure, "provider down") do
      while relayed.next_item
      end
    end
  end

  # Upstream's `a_relayed_error_keeps_its_kind`: the origin's failure crosses
  # the bus as its report, and the relay surfaces that report's kind.
  it "relays an origin failure as its report" do
    origin = relay_origin("start", "fail")
    relayed = Crig::Streaming::RelayedStream.relay("mock", origin.into_relay)

    error = expect_raises(Crig::ProviderError) do
      while relayed.next_item
      end
    end

    error.kind.should eq(Crig::ErrorKind::Provider)
    error.message.should eq("ProviderError: provider down")
    report = error.relayed.should_not be_nil
    report.kind.should eq(Crig::ErrorKind::Provider)
    report.message.should eq("ProviderError: provider down")
    report.retryable?.should be_false
  end

  it "relays the origin, its items and then its response" do
    origin = relay_origin("start", "hi", "end")
    events = origin.into_relay

    # The origin comes first, so a reply cut short still knows where it is from.
    first = events.next
    first.should be_a(Crig::Streaming::Relayed)
    stated = first.as(Crig::Streaming::Relayed)
    stated.kind.origin?.should be_true
    stated.origin.not_nil!.provider.should eq("completion-spec")
    stated.origin.not_nil!.model.should eq("spec-1")

    seen = [] of String
    loop do
      relayed = events.next
      relayed.should be_a(Crig::Streaming::Relayed)
      entry = relayed.as(Crig::Streaming::Relayed)
      if entry.kind.item?
        if text = entry.item.try(&.event).try(&.text)
          seen << text
        end
        next
      end
      entry.kind.done?.should be_true
      relay_text(entry.response.not_nil!).should eq("hi")
      break
    end
    seen.should eq(["hi"])
    events.next.should be_a(Iterator::Stop)
  end

  it "takes the origin the relay states, and keeps its label without one" do
    origin = relay_origin("start", "hi", "end")
    relayed = Crig::Streaming::RelayedStream.relay("mock", origin.into_relay)

    # The origin item arrives before the first part, so even a cut reply states
    # where it is from.
    relayed.next_item.should_not be_nil
    relayed.partial.provider.should eq("completion-spec")
    relayed.finish.provider.should eq("completion-spec")

    # A relay that states no origin keeps its label.
    labelled = Crig::Streaming::RelayedStream.relay(
      "mock", origin.into_relay.select { |relayed| !relayed.kind.origin? })
    labelled.partial.provider.should eq("mock")
  end

  it "yields nothing from a drained relay" do
    origin = relay_origin("start", "once", "end")
    relayed = Crig::Streaming::RelayedStream.relay("mock", origin.into_relay)

    relayed.finish
    relayed.next_item.should be_nil
  end
end
