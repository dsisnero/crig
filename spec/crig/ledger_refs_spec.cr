require "../spec_helper"

# The parity ledger names, for every pinned upstream symbol, the Crystal file
# that carries it (`plans/inventory/rust_port_inventory.tsv`, `crystal_refs`).
# `make inventory` proves each named file exists; this proves the right
# **provider's** file is named: a row for one provider's type pointed at another
# provider's source is evidence that reads as progress and is not.
#
# The rule is deliberately narrow, so it cannot cry wolf:
#
# - only rows whose symbol kind is a `struct`, `enum`, `func` or `method` — a
#   dialect `const` is named after the provider it describes, so its evidence
#   legitimately lives with that provider, and a recorded `test` may be about
#   another provider's dialect;
# - only **source** references (`src/crig/providers/…`): a spec may exercise a
#   wire another provider owns, which is exactly what a cross-dialect cell is;
# - shared machinery lives under `providers/internal/`, which both trees name the
#   same way.
#
# The list below is for a reference that is right for a reason worth writing
# down; it is empty today.
private LEDGER_CROSS_PROVIDER_EXCEPTIONS = [] of String

private LEDGER_SYMBOL_KINDS = %w[struct enum func method]

private def ledger_rows : Array(Array(String))
  path = File.join(__DIR__, "..", "..", "plans", "inventory", "rust_port_inventory.tsv")
  File.read(path).lines.compact_map do |line|
    next if line.starts_with?("#") || line.blank?

    line.split('\t')
  end
end

# The provider a path names (`ollama`, `openai`, `gemini` …), when it names one.
private def ledger_provider(path : String) : String?
  # Both trees name a provider the same way after `providers/`: the pinned
  # upstream source (`src/providers/…`) and the port (`src/crig/providers/…`).
  match = path.strip.match(/providers\/([a-z0-9_]+)(?:\/|\.cr)/)
  match.try(&.[1])
end

describe "the parity ledger's evidence" do
  it "names a file under the provider each symbol belongs to" do
    offenders = [] of String

    ledger_rows.each do |row|
      source_id, kind, _status, refs = row
      next unless refs && refs != "-"
      next unless LEDGER_SYMBOL_KINDS.includes?(kind)

      provider = ledger_provider(source_id)
      next unless provider

      refs.split(',').each do |ref|
        path = ref.split(':').first.strip
        next if path.starts_with?("spec/")

        referenced = ledger_provider(path)
        next unless referenced
        next if referenced == provider
        next if LEDGER_CROSS_PROVIDER_EXCEPTIONS.includes?(source_id)

        offenders << "#{source_id} names #{path}"
      end
    end

    offenders.should be_empty
  end
end
