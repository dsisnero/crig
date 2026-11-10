require "../../spec_helper"

describe Crig::Wire::Call do
  it "shares instrumentation with the driver when an operation receives the call" do
    call = Crig::Wire::Call.new(Crig::Wire::Descriptor.new("openai"), Crig::Wire::Mode::Unary)
    driver_call = call
    span = Crig::Telemetry::SpanBuilder.new("openai", "tts-1", Crig::Telemetry::GenAiOperation::AudioGeneration).build
    call.instrument(span)
    driver_call.span.should eq(span)
  end
end
