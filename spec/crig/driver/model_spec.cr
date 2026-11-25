require "../../spec_helper"

# Characterization of the driver's `Model` and the transport reply
# vocabulary from `driver.rs` (upstream #2538, #2613): a transport opens a
# reply, the driver reads its frames, and the folded response carries the
# driver-written provider, request id, and raw body exactly once.
describe "Driver model (v0.43)" do
  describe Crig::Wire::Opened do
    it "treats an empty request id as no id" do
      Crig::Wire::Opened(String).new([] of String).with_request_id("").request_id.should be_nil
      Crig::Wire::Opened(String).new([] of String).with_request_id("req_1").request_id.should eq("req_1")
    end
  end

  describe Crig::Driver::Model do
    it "calls a whole-document reply and stamps the driver's facts once" do
      document = JSON.parse(%({"text":"hi"}))
      transport = WireSpecLocalTransport.new(
        [Crig::HttpClient::WireFrame.text(%({"text":"hi"}))],
        request_id: "req_1",
        document: document,
      )
      model = Crig::Driver::Model.new(WireSpecDocWire.new, transport)

      response = model.call("say hi")

      response.text.should eq("hi")
      response.provider.should eq("echo")
      response.provider_request_id.should eq("req_1")
      response.raw.should eq(document)
    end

    # One rule: the transport's whole body, else the wire's reassembler. A
    # decoder keeps no document beside them (upstream's `Opened` owns it).
    it "states no document when neither the transport nor the wire states one" do
      transport = WireSpecLocalTransport.new([Crig::HttpClient::WireFrame.text(%({"text":"hi"}))])
      model = Crig::Driver::Model.new(WireSpecDocWire.new, transport)

      response = model.call("say hi")

      response.raw.should eq(JSON.parse("null"))
      response.provider_request_id.should be_nil
    end

    it "reports an empty transport request id as no id" do
      transport = WireSpecLocalTransport.new(
        [Crig::HttpClient::WireFrame.text(%({"text":"hi"}))],
        request_id: "",
      )
      model = Crig::Driver::Model.new(WireSpecDocWire.new, transport)

      model.call("say hi").provider_request_id.should be_nil
    end

    it "carries the wire's name, id, and capabilities" do
      model = Crig::Driver::Model.new(WireSpecDocWire.new, WireSpecLocalTransport.new([] of Crig::HttpClient::WireFrame))

      model.name.should eq("echo")
      model.id.should eq("echo-1")
      model.capabilities.should eq(
        Crig::Wire::Capabilities.completion(Crig::Completion::ProviderCapabilities.new)
      )
    end

    it "propagates a failure to open the reply" do
      model = Crig::Driver::Model.new(
        WireSpecDocWire.new,
        WireSpecFailingTransport.new(RuntimeError.new("no route")),
      )

      expect_raises(RuntimeError, "no route") do
        model.call("say hi")
      end
    end

    it "propagates a truncated reply" do
      model = Crig::Driver::Model.new(
        WireSpecDocWire.new,
        WireSpecLocalTransport.new([] of Crig::HttpClient::WireFrame),
      )

      error = expect_raises(Crig::ProviderError) do
        model.call("say hi")
      end
      error.truncated?.should be_true
      error.retryable?.should be_true
    end
  end
end
