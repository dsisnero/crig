require "../../spec_helper"

# A tool's liveness probe and the managed-registry contract (upstream
# `tool/contextual.rs`'s `LivenessFn`/`DynamicTool::is_live` and
# `tool/managed.rs`, #2538): a tool from a refreshable source reports whether its
# owner still serves it, a sink installs those tools under generation tokens, and a
# stale refresh cannot replace a newer registration.
private alias LiveTool = Crig::DynamicTool
private alias LiveToken = Crig::Tool::ManagedToolToken
private alias LiveParameters = JSON::Any

private def live_parameters : LiveParameters
  JSON.parse(%({"type":"object"}))
end

private def live_tool(name : String, live : Proc(Bool)? = nil) : LiveTool
  LiveTool.new(name, "says #{name}", live_parameters, liveness: live) do |args, _context|
    Crig::Tool::ToolResult.success(Crig::Tool::ToolOutput.text(args))
  end
end

# The registry the port ships: a `ToolServer` (and the handle `run` answers)
# implements the contract, so the cells drive the real thing rather than a fake
# (upstream `impl ManagedToolSink for ToolServerHandle`).
private def live_sink : Crig::ToolServerHandle
  Crig::ToolServer.new.run
end

# What a sink currently advertises, in advertisement order.
private def live_installed(sink : Crig::ToolServerHandle) : Array(String)
  sink.get_tool_defs(nil).map { |definition| definition.name.to_s }
end

describe "a tool's liveness" do
  it "is live unless its owner says otherwise" do
    live = live_tool("echo")
    live.is_live.should be_true

    gone = live_tool("echo", -> { false })
    gone.is_live.should be_false
  end

  # The probe is consulted each time, so a tool can disappear between listings.
  it "asks its owner every time it is asked" do
    serving = true
    tool = live_tool("echo", -> { serving })

    tool.is_live.should be_true
    serving = false
    tool.is_live.should be_false
  end
end

describe "a managed tool's token" do
  it "is one generation, and a fresh mint is another" do
    token = LiveToken.new

    token.should eq(token)
    token.should_not eq(LiveToken.new)
    # Copying a token keeps the generation it names.
    token.dup.should eq(token)
    token.clone.should eq(token)
  end
end

describe "a managed tool sink" do
  it "installs a generation per tool, last registration winning" do
    sink = live_sink

    first = sink.add_managed_tools([live_tool("a"), live_tool("b")])
    first.keys.sort!.should eq(["a", "b"])
    live_installed(sink).sort!.should eq(["a", "b"])

    # The same name registered again is a new generation.
    second = sink.add_managed_tools([live_tool("a")])
    second["a"].should_not eq(first["a"])
    live_installed(sink).sort!.should eq(["a", "b"])
  end

  # A tool whose owner is gone is not installed at all: it never reaches a listing.
  it "skips a tool whose owner is gone" do
    sink = live_sink

    installed = sink.add_managed_tools([live_tool("live"), live_tool("gone", -> { false })])

    installed.keys.should eq(["live"])
    live_installed(sink).should eq(["live"])
  end

  it "refreshes only the names whose generation is still current" do
    sink = live_sink
    expected = sink.add_managed_tools([live_tool("mine"), live_tool("shared")])
    # Another source takes `shared` over before this one refreshes.
    stolen = sink.add_managed_tools([live_tool("shared")])

    refreshed = sink.reconcile_managed_tools(
      {"mine" => expected["mine"], "shared" => expected["shared"]},
      [live_tool("mine"), live_tool("shared")],
    )

    # `mine` is this source's and refreshes; `shared` is not, so its current
    # generation stands and this refresh gets nothing for it.
    refreshed.keys.should eq(["mine"])
    live_installed(sink).sort!.should eq(["mine", "shared"])
    # `shared` still holds the generation the takeover minted.
    sink.add_managed_tools([live_tool("shared")]).keys.should eq(["shared"])
    stolen["shared"].should_not be_nil
  end

  it "removes a name the source no longer offers, and keeps the rest" do
    sink = live_sink
    expected = sink.add_managed_tools([live_tool("stays"), live_tool("goes")])

    refreshed = sink.reconcile_managed_tools(expected, [live_tool("stays")])

    refreshed.keys.should eq(["stays"])
    live_installed(sink).should eq(["stays"])
  end

  it "retires a managed tool whose owner disconnects before the refresh" do
    sink = live_sink
    serving = true
    probe = -> { serving }
    expected = sink.add_managed_tools([live_tool("served", probe), live_tool("other")])

    serving = false
    refreshed = sink.reconcile_managed_tools(
      {"other" => expected["other"]},
      [live_tool("other")],
    )

    # The disconnected name is gone; the still-live one refreshes under the
    # generation this source still holds.
    live_installed(sink).should eq(["other"])
    refreshed.keys.should eq(["other"])
    refreshed["other"].should_not eq(expected["other"])
  end

  it "moves a refreshed name to the end of the advertisement order" do
    sink = live_sink
    expected = sink.add_managed_tools([live_tool("first"), live_tool("second")])

    sink.reconcile_managed_tools(expected, [live_tool("second"), live_tool("first")])

    live_installed(sink).should eq(["second", "first"])
  end

  it "refuses a handle that reaches its server only over an inbox" do
    handle = Crig::ToolServerHandle.new("remote")

    error = expect_raises(Crig::ToolServerError) do
      handle.add_managed_tools([live_tool("a")])
    end

    error.message.to_s.should contain("not attached to a server")
  end
end
