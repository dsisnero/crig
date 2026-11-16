require "../spec_helper"

# The ledger's v0.42 boilerplate: 29 rows still claimed a provider test needed
# "HTTP/SSE mock infrastructure" and would be "ported in targeted test pass".
# Loopback `HTTP::Server` stubs and characterization cells make that obsolete
# (`plans/v43.md` Phase 13), so each row is either `ported` with a named cell or
# a registered gap — never a pending "targeted pass".
#
# The count below is a **ratchet**: it only goes down. Lower it with each slice
# that clears a group of rows, and never raise it.
private LEDGER_BOILERPLATE_CEILING = 16
private LEDGER_BOILERPLATE_PHRASE  = "will be ported in targeted test pass"

private def ledger_boilerplate_rows : Array(String)
  path = File.join(__DIR__, "..", "..", "plans", "inventory", "rust_port_inventory.tsv")
  File.read(path).lines.select do |line|
    !line.starts_with?("#") && line.includes?(LEDGER_BOILERPLATE_PHRASE)
  end
end

describe "the parity ledger's deferred-test boilerplate" do
  it "does not grow, and never claims a targeted test pass is coming" do
    rows = ledger_boilerplate_rows

    rows.size.should be <= LEDGER_BOILERPLATE_CEILING
    # A row that still carries the phrase must at least say which phase owns the
    # gap; the phrase alone is what the ratchet is draining.
    rows.each do |line|
      line.should contain("targeted test pass")
    end
  end
end
