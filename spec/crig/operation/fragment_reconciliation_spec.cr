require "../../spec_helper"
require "../../support/indexed_writer_sequences"

# Upstream operation/completion/tests.rs:
# a_new_id_under_an_index_continues_a_call_whose_arguments_are_incomplete.
# Keep this existing original cell on the adopted indexed writer, alongside
# the exact named-start/delta sequences.
describe "completion fragment reconciliation" do
  it "continues incomplete arguments when a gateway sends another id without a name" do
    _, response = IndexedWriterSequences.write do |writer|
      writer.fragment(0_u64, Crig::Operation::CallFragment.new(
        id: "x1", name: "lookup", arguments: %({"q":),
      ))
      writer.fragment(0_u64, Crig::Operation::CallFragment.new(
        id: "x2", name: "", arguments: %("x"}),
      ))
    end
    response.tool_calls.map(&.function.arguments).should eq([JSON.parse(%({"q":"x"}))])
  end
end
