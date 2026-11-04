require "../../spec_helper"

# Ported from the upstream driver test
# `a_request_the_operation_rejects_never_reaches_the_transport` (upstream
# #2538): an operation's `validate` runs before the request is encoded, so a
# rejected request fails every entry to the driver without a send, while an
# accepted one is sent exactly once.
describe "Driver request validation (v0.43)" do
  it "rejects a request before the transport is called" do
    transport = WireSpecCountingTransport.new
    model = Crig::Driver::Model.new(WireSpecGuardedWire.new, transport)

    expect_raises(Crig::ProviderError, "RequestError: the request is empty") do
      model.call("")
    end
    expect_raises(Crig::ProviderError, "RequestError: the request is empty") do
      model.stream("")
    end

    transport.sent.should eq(0)
  end

  it "sends a request the operation accepts" do
    transport = WireSpecCountingTransport.new
    model = Crig::Driver::Model.new(WireSpecGuardedWire.new, transport)

    response = model.call("hello")

    response.text.should eq("hello")
    transport.sent.should eq(1)
  end

  it "accepts every request when an operation declares no validation" do
    transport = WireSpecCountingTransport.new
    model = Crig::Driver::Model.new(WireSpecDocWire.new, transport)

    model.call("anything").text.should eq("hello")
    transport.sent.should eq(1)
  end
end
