require "../../spec_helper"

# Ported from `completion/handle.rs` (upstream #2419's model labels): a model
# label that persists as a bare string and compares by its label, which a
# runtime resolves to a live handle. The Rust type wraps `Arc<str>` for cheap
# clones; Crystal's struct holds a `String` (documented divergence), so the
# behavior under test is the transparent serde, the label accessors, and the
# comparison/identity surface.
private struct ModelRefHolder
  include JSON::Serializable

  getter model : Crig::Completion::ModelRef

  def initialize(@model : Crig::Completion::ModelRef)
  end
end

describe Crig::Completion::ModelRef do
  it "carries its label" do
    ref = Crig::Completion::ModelRef.new("assistant")

    ref.as_str.should eq("assistant")
    ref.to_s.should eq("assistant")
    ref.should eq("assistant")
    ref.should_not eq("other")
    Crig::Completion::ModelRef.new("assistant").should eq(ref)
  end

  it "serializes as a bare string and reads back" do
    ref = Crig::Completion::ModelRef.new("assistant")

    ref.to_json.should eq(%("assistant"))
    Crig::Completion::ModelRef.from_json(%("assistant")).should eq(ref)
  end

  it "round-trips through a serializable field as a string" do
    holder = ModelRefHolder.new(Crig::Completion::ModelRef.new("assistant"))

    holder.to_json.should eq(%({"model":"assistant"}))
    ModelRefHolder.from_json(holder.to_json).model.should eq("assistant")
  end

  it "compares and hashes by label" do
    labels = {} of Crig::Completion::ModelRef => Int32
    labels[Crig::Completion::ModelRef.new("assistant")] = 1

    labels[Crig::Completion::ModelRef.new("assistant")].should eq(1)
    Crig::Completion::ModelRef.new("assistant").hash.should eq(Crig::Completion::ModelRef.new("assistant").hash)
  end

  it "builds from a string and renders as one" do
    Crig::Completion::ModelRef.from("assistant").as_str.should eq("assistant")
    Crig::Completion::ModelRef.new("assistant").to_s.should eq("assistant")
    (Crig::Completion::ModelRef.new("alpha") < Crig::Completion::ModelRef.new("beta")).should be_true
  end
end
