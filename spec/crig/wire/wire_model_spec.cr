require "../../spec_helper"

# Characterization of the `wire.rs` data-model vocabulary: `Mode`, `Flow`,
# `Reply`, `Descriptor`, and `Call` (upstream #2538, #2613).
describe "Wire model vocabulary (v0.43)" do
  describe Crig::Wire::Mode do
    it "names the two reply modes" do
      Crig::Wire::Mode::Unary.value.should eq(0)
      Crig::Wire::Mode::Streaming.value.should eq(1)
    end
  end

  describe Crig::Wire::Flow do
    it "distinguishes a continuing reply from an ended one" do
      Crig::Wire::Flow::More.more?.should be_true
      Crig::Wire::Flow::More.ended?.should be_false
      Crig::Wire::Flow::Ended.ended?.should be_true
      Crig::Wire::Flow::Ended.more?.should be_false
    end
  end

  describe Crig::Wire::Reply do
    it "carries the driver's facts about one reply" do
      raw = JSON::Any.new({"id" => JSON::Any.new("body")})
      reply = Crig::Wire::Reply.new(
        provider: "wire",
        raw: raw,
        provider_request_id: "req-1",
      )

      reply.provider.should eq("wire")
      reply.raw.should eq(raw)
      reply.provider_request_id.should eq("req-1")
    end

    it "leaves the request id absent and the raw document null by default" do
      reply = Crig::Wire::Reply.new(provider: "wire")
      reply.provider_request_id.should be_nil
      reply.raw.raw.should be_nil
    end
  end

  describe Crig::Wire::Descriptor do
    it "names a wire and addresses no model by default" do
      descriptor = Crig::Wire::Descriptor.new("echo")
      descriptor.name.should eq("echo")
      descriptor.model.should be_nil
      descriptor.capabilities.should eq(Crig::Wire::Capabilities.new)
      descriptor.telemetry.should be_nil
    end

    it "names the model it addresses and the capabilities it accounts for" do
      capabilities = Crig::Wire::Capabilities.embedding(5, 10)
      descriptor = Crig::Wire::Descriptor.new("echo")
        .model("echo-1")
        .capabilities(capabilities)

      descriptor.model.should eq("echo-1")
      descriptor.capabilities.should eq(capabilities)
    end

    it "records the endpoint's own telemetry operation per mode" do
      descriptor = Crig::Wire::Descriptor.new("gemini").telemetry(
        ->(mode : Crig::Wire::Mode) do
          mode.unary? ? Crig::Telemetry::GenAiOperation::GenerateContent : Crig::Telemetry::GenAiOperation::ChatStreaming
        end
      )

      telemetry = descriptor.telemetry.not_nil!
      telemetry.call(Crig::Wire::Mode::Unary).should eq(Crig::Telemetry::GenAiOperation::GenerateContent)
      telemetry.call(Crig::Wire::Mode::Streaming).should eq(Crig::Telemetry::GenAiOperation::ChatStreaming)
    end
  end

  describe Crig::Wire::Call do
    it "records the wire and mode, with no span until instrumented" do
      descriptor = Crig::Wire::Descriptor.new("echo")
      call = Crig::Wire::Call.new(descriptor, Crig::Wire::Mode::Unary)

      call.wire.should eq(descriptor)
      call.mode.should eq(Crig::Wire::Mode::Unary)
      call.span.should be_nil

      meta = Tracing::Metadata.new("chat", "crig", Tracing::Level::INFO)
      call.instrument(Tracing::Span.new(meta))
      call.span.should_not be_nil
    end
  end
end
