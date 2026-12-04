require "../../spec_helper"

# Both cells from upstream tests/out_of_tree_decoder.rs, using a made-up
# vendor's own frame type and only the public completion writer.
private def out_of_tree_model
  Crig::Driver::Model.new(OutOfTreeSpec::Vendor.new, OutOfTreeSpec::Recorded.new)
end

private def out_of_tree_request
  Crig::Completion::Request::CompletionRequest.new([
    Crig::Completion::Message.user("add and multiply"),
  ])
end

describe "an out-of-tree completion decoder" do
  it "folds interleaved calls with late ids under their own ids" do
    response = out_of_tree_model.call(out_of_tree_request)

    response.text.should eq("Adding and multiplying.")
    response.tool_calls.map do |call|
      {call.id.wire, call.function.name.to_s, call.function.arguments}
    end.should eq([
      {"call_a", "add", JSON.parse(%({"a":1,"b":2}))},
      {"call_b", "multiply", JSON.parse(%({"x":2,"y":3}))},
    ])
  end

  it "rebuilds the vendor document on both unary and streamed paths" do
    expected = JSON.parse(<<-'JSON')
      {
        "text": "Adding and multiplying.",
        "calls": [
          {"id": "call_a", "name": "add", "arguments": "{\"a\":1,\"b\":2}"},
          {"id": "call_b", "name": "multiply", "arguments": "{\"x\":2,\"y\":3}"}
        ],
        "done": true
      }
      JSON

    out_of_tree_model.call(out_of_tree_request).raw.should eq(expected)
    out_of_tree_model.stream(out_of_tree_request).finish.raw.should eq(expected)
  end
end
