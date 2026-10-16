require "../../spec_helper"

# Characterization of the wire reply core from `wire.rs` (upstream #2538,
# #2613): the `Operation` contract, the whole-answer `Fold`, and the `Out`
# writer over `Shared`. Upstream exercises these through the driver; the
# driver/transport layers are not ported yet, so the contracts are pinned here.
describe "Wire reply core (v0.43)" do
  describe Crig::Operation::Whole do
    it "folds the provider's end into the response" do
      fold = WireSpecFold.new
      response = fold.finish(WireSpecEnd.new("hi"), Crig::Wire::Reply.new(provider: "echo"))
      response.text.should eq("hi")
    end

    it "provides the fold contract's absorb step" do
      WireSpecFold.new.responds_to?(:absorb).should be_true
      WireSpecFold.new.responds_to?(:finish).should be_true
    end
  end

  describe Crig::Wire::Shared do
    it "carries the fold and starts with no reply facts" do
      shared = wire_spec_shared
      shared.fold.should be_a(WireSpecFold)
      shared.items.should be_empty
      shared.end_value.should be_nil
      shared.raw.should be_nil
      shared.request_id.should be_nil
      shared.document.should be_nil
      shared.route.should eq("")
    end
  end

  describe Crig::Wire::Out do
    it "records the reply's provider document as the raw body" do
      shared = wire_spec_shared
      writer = WireSpecOut.new(shared)
      document = JSON.parse(%({"text":"hi"}))
      writer.raw(document)
      shared.raw.should eq(document)
    end

    it "ends the reply with the provider's end" do
      shared = wire_spec_shared
      writer = WireSpecOut.new(shared)
      flow = writer.end(WireSpecEnd.new("hi"))

      flow.ended?.should be_true
      flow.more?.should be_false
      shared.end_value.not_nil!.text.should eq("hi")
    end

    it "appends an unmodeled payload as an unknown item, never dropping it" do
      shared = wire_spec_shared
      writer = WireSpecOut.new(shared)
      payload = Crig::Streaming::UnknownPayload.new(JSON.parse(%({"x":1})))
      writer.unknown(payload)

      shared.items.size.should eq(1)
      item = shared.items.last
      item.kind.unknown?.should be_true
      item.kind.event?.should be_false
    end
  end
end
