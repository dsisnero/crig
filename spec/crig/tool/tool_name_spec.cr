require "../../spec_helper"

# Upstream `tool/contextual.rs::tool_name::<T>()`: a typed tool's `NAME` read as
# a `ToolName`, for a caller that has the type but not an instance.
module Crig
  private struct ToolNameProbe
    NAME = "ping"

    include Crig::Tool(JSON::Any, String)

    def description : String
      "Replies with pong."
    end

    def parameters : JSON::Any
      JSON.parse(%({"type":"object","properties":{}}))
    end

    def call_typed(args : JSON::Any) : String
      "pong"
    end
  end

  describe "Crig.tool_name" do
    it "reads a typed tool's NAME as a ToolName" do
      name = Crig.tool_name(ToolNameProbe)

      name.should be_a(Crig::Completion::ToolName)
      name.should eq("ping")
    end

    it "names the same tool its definition does" do
      definition = Crig.tool_definition(ToolNameProbe.new)

      definition.name.should eq(Crig.tool_name(ToolNameProbe))
      definition.description.should eq("Replies with pong.")
    end

    it "is what a forced tool choice carries" do
      choice = Crig::Completion::ToolChoice.specific([Crig.tool_name(ToolNameProbe)])

      choice.kind.specific?.should be_true
      choice.function_names.should eq([Crig::Completion::ToolName.new("ping")])
    end
  end
end
