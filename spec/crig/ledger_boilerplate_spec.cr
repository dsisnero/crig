require "../spec_helper"

# The ledger must carry no v0.42 "will be ported in targeted test pass" row. That
# wording claimed a provider test needed "HTTP/SSE mock infrastructure" and would
# be ported later; loopback `HTTP::Server` stubs and characterization cells make
# it obsolete (`plans/v43.md` Phase 13), so every row is either `ported` with a
# named cell or a registered gap.
#
# The deferral is drained: 29 rows became 0, one group at a time (Ollama's think
# levels, OpenAI's document and `response_format` cells — which were already
# covered — ChatGPT's device-code records, Copilot's GitHub-token records, and
# finally Copilot's response envelopes and the Responses `service_tier` strings).
# A row that carries the phrase again fails this cell, so the deferral cannot
# quietly reopen.
private LEDGER_BOILERPLATE_PHRASE = "will be ported in targeted test pass"

private def ledger_boilerplate_rows : Array(String)
  path = File.join(__DIR__, "..", "..", "plans", "inventory", "rust_port_inventory.tsv")
  File.read(path).lines.select do |line|
    !line.starts_with?("#") && line.includes?(LEDGER_BOILERPLATE_PHRASE)
  end
end

describe "the parity ledger's deferred-test boilerplate" do
  it "is gone, and cannot come back" do
    ledger_boilerplate_rows.should be_empty
  end
end
