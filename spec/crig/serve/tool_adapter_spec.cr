require "../../spec_helper"

# A tool as a handler (upstream `serve/adapters.rs`'s `ToolAdapter`, `ToolFn` and
# `ToolCallback`, #2538): the effect's call reaches the bound tool with the context
# the dispatch lends it, what the tool publishes comes back beside the dispatch, and
# a handler never runs a tool other than the one its key names.
private alias ToolAdapterKind = Crig::Effect::EffectKind
private alias ToolAdapterDispatch = Crig::Serve::Dispatch
private alias ToolAdapterId = Crig::Effect::EffectId
private alias ToolContextValue = Crig::Tool::ToolContext
private alias ToolPublishedValue = Crig::Tool::PublishedContext
private alias ToolResultValue = Crig::Tool::ToolResult
private alias ToolOutputValue = Crig::Tool::ToolOutput

# A runtime handle of the kind a driver lends a call: the spec's own type.
private class ToolAdapterHandle
  getter label : String

  def initialize(@label : String)
  end
end

# A tool that also describes itself for retrieval: its stored context and the
# documents it is embedded by.
private class RetrievableTool
  include Crig::ToolEmbeddingDyn

  getter name : String
  getter description : String
  getter parameters : JSON::Any

  def initialize(@name : String, @description : String, @parameters : JSON::Any)
  end

  def call(args : String) : String
    args
  end

  def context : JSON::Any
    JSON.parse(%({"nested":1}))
  end

  def embedding_docs : Array(String)
    [@description]
  end
end

private def tool_parameters : JSON::Any
  JSON.parse(%({"type":"object","properties":{"a":{"type":"number"}}}))
end

private def tool_adapter_dispatch(*, streaming = false) : ToolAdapterDispatch
  ToolAdapterDispatch.new(ToolAdapterId.from_raw(1_u64), streaming)
end

private def tool_answer(reply : Crig::Serve::Reply) : Crig::Effect::Outcome
  reply.into_outcome.as(Crig::Effect::Outcome)
end

describe Crig::Serve::ToolAdapter do
  it "advertises the tool it wraps" do
    tool = Crig::DynamicTool.new("add", "adds numbers", tool_parameters) do |args, context|
      ToolResultValue.success(ToolOutputValue.text(args))
    end
    adapter = Crig::Serve::ToolAdapter.new(tool)

    descriptor = adapter.descriptor
    descriptor.key.as_str.should eq("tool:add")
    descriptor.family.kind.tool?.should be_true
    descriptor.family.name.should eq("add")
    descriptor.family.description.should eq("adds numbers")
    descriptor.family.parameters.should eq(tool_parameters)
    descriptor.family.embedding.should be_nil
  end

  # The effect's call reaches the bound tool with the context the dispatch lends:
  # the caller's inbound values, and every runtime handle of the dispatch.
  it "runs the tool it is bound to with the dispatch's context" do
    seen = nil.as(ToolContextValue?)
    tool = Crig::DynamicTool.new("add", "adds numbers", tool_parameters) do |args, context|
      seen = context
      ToolResultValue.success(ToolOutputValue.text(args))
    end
    adapter = Crig::Serve::ToolAdapter.new(tool)

    inbound = ToolContextValue.new
    inbound.insert("caller")
    handle = ToolAdapterHandle.new("runtime")
    dispatch = tool_adapter_dispatch
      .with_scope(inbound)
      .with_scope(handle)

    answer = tool_answer(
      adapter.serve(ToolAdapterKind.tool_call("add", %({"a":1})), dispatch),
    )

    answer.kind.tool_result?.should be_true
    answer.tool_result.try(&.output.render).should eq(%({"a":1}))
    seen.try(&.get(String)).should eq("caller")
    seen.try(&.scope(ToolAdapterHandle)).should be(handle)
  end

  # What the tool published is handed back beside the dispatch, and never with a
  # runtime handle attached to it.
  it "publishes what the tool published beside the dispatch" do
    tool = Crig::DynamicTool.new("add", "adds numbers", tool_parameters) do |_args, context|
      context.insert_result("metadata")
      ToolResultValue.success(ToolOutputValue.text("done"))
    end
    adapter = Crig::Serve::ToolAdapter.new(tool)
    published = ToolPublishedValue.new
    dispatch = tool_adapter_dispatch
      .with_scope(ToolAdapterHandle.new("runtime"))
      .with_scope(published)

    tool_answer(adapter.serve(ToolAdapterKind.tool_call("add", "{}"), dispatch))

    taken = published.take
    taken.should_not be_nil
    taken.try(&.result(String)).should eq("metadata")
    taken.try(&.scope(ToolAdapterHandle)).should be_nil
  end

  # Key routing must not invoke a different tool than the bound target.
  it "refuses to run a tool other than the one it is bound to" do
    tool = Crig::DynamicTool.new("add", "adds numbers", tool_parameters) do |_args, _context|
      ToolResultValue.success(ToolOutputValue.text("ran"))
    end
    adapter = Crig::Serve::ToolAdapter.new(tool)

    answer = adapter.serve(ToolAdapterKind.tool_call("subtract", "{}"), tool_adapter_dispatch)

    report = answer.into_outcome.as(Crig::ErrorReport)
    report.kind.should eq(Crig::ErrorKind::Internal)
    report.message.should eq("tool handler `add` asked to run `subtract`")
  end

  it "refuses an effect of another family" do
    tool = Crig::DynamicTool.new("add", "adds numbers", tool_parameters) do |_args, _context|
      ToolResultValue.success(ToolOutputValue.text("ran"))
    end
    adapter = Crig::Serve::ToolAdapter.new(tool)

    answer = adapter.serve(ToolAdapterKind.custom("other", JSON.parse(%(null))), tool_adapter_dispatch)

    report = answer.into_outcome.as(Crig::ErrorReport)
    report.kind.should eq(Crig::ErrorKind::HandlerUnavailable)
    report.message.should eq("a tool_call handler cannot serve a `other` effect")
  end

  # A tool that describes itself for retrieval carries its stored context and the
  # documents it is embedded by.
  it "carries a retrievable tool's embedding description" do
    tool = Crig::DynamicTool.new("add", "adds numbers", tool_parameters) do |_args, _context|
      ToolResultValue.success(ToolOutputValue.text("ran"))
    end
    embedded = Crig::EmbeddedToolBox.new(
      RetrievableTool.new("add", "adds numbers", tool_parameters),
    )
    adapter = Crig::Serve::ToolAdapter.retrievable(embedded)

    adapter.descriptor.family.embedding.try(&.context).should eq(JSON.parse(%({"nested":1})))
    adapter.descriptor.family.embedding.try(&.embedding_docs).should eq(["adds numbers"])
    # The plain constructor still wraps a tool without one.
    Crig::Serve::ToolAdapter.new(tool).descriptor.family.embedding.should be_nil
  end
end

describe Crig::Serve::ToolFn do
  # A runtime-defined tool: a name, a schema and a callback, with no tool type of
  # its own.
  it "serves the callback it was built with" do
    seen = nil.as(String?)
    handler = Crig::Serve::ToolFn.new(
      "echo",
      "echoes its arguments",
      tool_parameters,
    ) do |args, context|
      context.insert_result("seen")
      seen = args
      ToolResultValue.success(ToolOutputValue.text(args))
    end

    descriptor = handler.descriptor
    descriptor.key.as_str.should eq("tool:echo")
    descriptor.family.kind.tool?.should be_true
    descriptor.family.name.should eq("echo")
    descriptor.family.description.should eq("echoes its arguments")
    descriptor.family.parameters.should eq(tool_parameters)

    published = ToolPublishedValue.new
    dispatch = tool_adapter_dispatch.with_scope(published)
    answer = tool_answer(handler.serve(ToolAdapterKind.tool_call("echo", %({"b":2})), dispatch))

    answer.kind.tool_result?.should be_true
    answer.tool_result.try(&.output.render).should eq(%({"b":2}))
    seen.should eq(%({"b":2}))
    published.take.try(&.result(String)).should eq("seen")
  end

  it "names itself through the callback it holds" do
    handler = Crig::Serve::ToolFn.new("echo", "echoes", tool_parameters) do |args, _context|
      ToolResultValue.success(ToolOutputValue.text(args))
    end

    handler.name.should eq("echo")
    handler.description.should eq("echoes")
    handler.parameters.should eq(tool_parameters)
  end
end
