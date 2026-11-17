require "../../spec_helper"

# Ported from `serve/mod.rs` (upstream #2538): the driver's queue capacities and
# per-handler ordering policy are **data**, retained so a recording and its
# replay agree about how many commands and events a run held.
describe Crig::Serve::ServingPolicy do
  it "defaults to sixteen commands, sixty-four events and concurrent serving" do
    policy = Crig::Serve::ServingPolicy.default

    policy.command_capacity.should eq(16)
    policy.stream_capacity.should eq(64)
    policy.serial_per_handler?.should be_false
  end

  it "travels as the data it is" do
    policy = Crig::Serve::ServingPolicy.new(
      command_capacity: 8,
      stream_capacity: 32,
      serial_per_handler: true,
    )

    policy.to_json.should eq(%({"command_capacity":8,"stream_capacity":32,"serial_per_handler":true}))

    rebuilt = Crig::Serve::ServingPolicy.from_json(policy.to_json)
    rebuilt.should eq(policy)
    rebuilt.serial_per_handler?.should be_true
  end
end
