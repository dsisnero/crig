require "../../spec_helper"

# A tool's liveness probe and the managed-registry contract (upstream
# `tool/contextual.rs`'s `LivenessFn`/`DynamicTool::is_live` and
# `tool/managed.rs`, #2538): a tool from a refreshable source reports whether its
# owner still serves it, a sink installs those tools under generation tokens, and a
# stale refresh cannot replace a newer registration.
private alias LiveTool = Crig::DynamicTool
private alias LiveToken = Crig::Tool::ManagedToolToken
private alias LiveSink = Crig::Tool::ManagedToolSink
private alias LiveParameters = JSON::Any

private def live_parameters : LiveParameters
  JSON.parse(%({"type":"object"}))
end

private def live_tool(name : String, live : Proc(Bool)? = nil) : LiveTool
  LiveTool.new(name, "says #{name}", live_parameters, liveness: live) do |args, _context|
    Crig::Tool::ToolResult.success(Crig::Tool::ToolOutput.text(args))
  end
end

# A registry that keeps what it installed, so the contract's rules are
# observable: one entry per name, with the generation that owns it.
private class LiveRecordingSink < Crig::Tool::ManagedToolSink
  # What is installed: name => {tool, token that owns it}.
  getter tools = {} of String => {LiveTool, LiveToken}

  def add_managed_tools(tools : Array(LiveTool)) : Hash(String, LiveToken)
    install(tools)
  end

  def reconcile_managed_tools(
    expected : Hash(String, LiveToken),
    tools : Array(LiveTool),
  ) : Hash(String, LiveToken)
    # Names this source no longer offers and still owns are removed.
    offered = tools.map(&.name)
    @tools.keys.each do |name|
      owner = @tools[name][1]
      mine = expected[name]?
      @tools.delete(name) if !offered.includes?(name) && mine && mine == owner
    end
    # A name is this source's to refresh only while the generation it expected is
    # still the one installed.
    fresh = tools.select do |tool|
      mine = expected[tool.name]?
      owner = @tools[tool.name]?
      !mine.nil? && !owner.nil? && mine == owner[1]
    end
    install(fresh)
  end

  # Last registration wins, a tool whose owner is gone is skipped, and the answer
  # is one generation per installed name.
  private def install(tools : Array(LiveTool)) : Hash(String, LiveToken)
    installed = {} of String => LiveToken
    tools.each do |tool|
      next unless tool.is_live

      token = LiveToken.new
      @tools[tool.name] = {tool, token}
      installed[tool.name] = token
    end
    installed
  end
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
    sink = LiveRecordingSink.new

    first = sink.add_managed_tools([live_tool("a"), live_tool("b")])
    first.keys.sort!.should eq(["a", "b"])
    sink.tools.size.should eq(2)

    # The same name registered again is a new generation.
    second = sink.add_managed_tools([live_tool("a")])
    second["a"].should_not eq(first["a"])
    sink.tools["a"][1].should eq(second["a"])
  end

  # A tool whose owner is gone is not installed at all: it never reaches a listing.
  it "skips a tool whose owner is gone" do
    sink = LiveRecordingSink.new

    installed = sink.add_managed_tools([live_tool("live"), live_tool("gone", -> { false })])

    installed.keys.should eq(["live"])
    sink.tools.has_key?("gone").should be_false
  end

  it "refreshes only the names whose generation is still current" do
    sink = LiveRecordingSink.new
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
    sink.tools["shared"][1].should eq(stolen["shared"])
  end

  it "removes a name the source no longer offers, and keeps the rest" do
    sink = LiveRecordingSink.new
    expected = sink.add_managed_tools([live_tool("stays"), live_tool("goes")])

    refreshed = sink.reconcile_managed_tools(expected, [live_tool("stays")])

    refreshed.keys.should eq(["stays"])
    sink.tools.has_key?("goes").should be_false
    sink.tools.has_key?("stays").should be_true
  end
end
