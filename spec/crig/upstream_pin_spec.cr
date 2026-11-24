require "../spec_helper"

# `Crig::UPSTREAM_COMMIT` is the revision this build ports, and the ledger's
# header names the same revision as its baseline, so a re-pin cannot move one
# without the other. (The v0.44.0 re-pin moved `vendor/rig`, the README and the
# plans but left this constant on v0.43.0's commit; this cell is why that cannot
# happen silently again.)
describe "the upstream pin" do
  it "is the commit the parity ledger is based on" do
    ledger = File.join(__DIR__, "..", "..", "plans", "inventory", "rust_port_inventory.tsv")
    header = File.read(ledger).lines.first
    pinned = header[%r{\(([0-9a-f]{40})\)}, 1]

    pinned.should_not be_nil
    Crig::UPSTREAM_COMMIT.should eq(pinned)
  end
end
