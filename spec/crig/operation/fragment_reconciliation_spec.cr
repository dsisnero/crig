require "../../spec_helper"

# Upstream operation/completion/tests.rs:
# a_new_id_under_an_index_continues_a_call_whose_arguments_are_incomplete.
# This cell already works through the old public writer; do not confuse its
# final-value assertion with the still-missing named-start/delta protocol.
describe "completion fragment reconciliation" do
  it "continues incomplete arguments when a gateway sends another id without a name" do
    turn = Crig::Operation::Turn.relayed("test")
    shared = Crig::Wire::Shared(
      Crig::Operation::Completion,
      Crig::Streaming::StreamEvent,
      Crig::Operation::Finish,
      Crig::Operation::Turn,
    ).new(turn)
    writer = CompletionSpecOut::Type.new(shared)
    writer.call_fragment(0, Crig::Operation::CallFragment.new(
      id: "x1", name: "lookup", arguments: %({"q":),
    ))
    writer.call_fragment(0, Crig::Operation::CallFragment.new(
      id: "x2", name: "", arguments: %("x"}),
    ))
    writer.end(Crig::Operation::Finish.new)

    response = Crig::Driver.settle(shared, Crig::Wire::Reply.new(provider: "test"))
    response.tool_calls.map(&.function.arguments).should eq([JSON.parse(%({"q":"x"}))])
  end
end
