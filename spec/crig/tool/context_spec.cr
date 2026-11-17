require "../../spec_helper"

module Crig::Tool
  describe ToolContext do
    it "separates inbound and result values" do
      context = ToolContext.new
      context.insert(42_u32)
      context.insert_result("request-1")

      context.get(UInt32).should eq(42_u32)
      context.result(String).should eq("request-1")

      dispatched = context.for_dispatch
      dispatched.get(UInt32).should eq(42_u32)
      dispatched.result(String).should be_nil
    end

    it "insert and get returns value" do
      c = ToolContext.new
      c.insert(42_u32)
      c.get(UInt32).should eq(42_u32)
    end

    it "get missing type returns nil" do
      ToolContext.new.get(UInt32).should be_nil
    end

    it "insert overwrites and returns previous" do
      c = ToolContext.new
      c.insert(1_u32)
      c.insert(2_u32).should eq(1_u32)
      c.get(UInt32).should eq(2_u32)
    end

    it "different types are independent" do
      c = ToolContext.new
      c.insert(42_u32)
      c.insert("hello")
      c.get(UInt32).should eq(42_u32)
      c.get(String).should eq("hello")
    end

    it "contains tracks types" do
      c = ToolContext.new
      c.insert(42_u32)
      c.contains?(UInt32).should be_true
      c.contains?(String).should be_false
    end

    it "remove returns value and clears entry" do
      c = ToolContext.new
      c.insert(42_u32)
      c.remove(UInt32).should eq(42_u32)
      c.contains?(UInt32).should be_false
    end

    it "remove missing type returns nil" do
      ToolContext.new.remove(UInt32).should be_nil
    end

    it "require present returns value" do
      c = ToolContext.new
      c.insert(42_u32)
      c.require(UInt32).should eq(42_u32)
    end

    it "require missing raises MissingToolContext" do
      expect_raises(MissingToolContext) do
        ToolContext.new.require(UInt32)
      end
    end

    it "is empty only when neither inbound values nor result metadata remain" do
      context = ToolContext.new
      context.empty?.should be_true

      context.insert(1_u32)
      context.empty?.should be_false
      context.remove(UInt32)
      context.empty?.should be_true

      # Result metadata is part of the context too (upstream
      # `ToolContext::is_empty` checks both maps), so a context holding only
      # published results is not empty.
      context.insert_result("meta")
      context.empty?.should be_false
      # `size` still counts inbound values only, as upstream's `len` does.
      context.size.should eq(0)
    end

    it "reports which types it holds without their values" do
      context = ToolContext.new
      context.insert("top-secret-host-value")
      context.insert_result(7_u32)

      # Upstream's `Debug` prints the slot keys and never the values, so a
      # context can be logged without spilling host data (#2546's rule).
      rendered = context.inspect
      rendered.includes?("top-secret-host-value").should be_false
      rendered.should contain("String")
      rendered.should contain("UInt32")
      rendered.should contain("inbound_types")
      rendered.should contain("result_types")
    end

    it "result metadata round trips and requires" do
      c = ToolContext.new
      c.insert_result(7_u32)
      c.result(UInt32).should eq(7_u32)
      c.require_result(UInt32).should eq(7_u32)
      c.get(UInt32).should be_nil
    end

    it "dispatch snapshot isolates inbound and publishes only result metadata" do
      c = ToolContext.new
      c.insert(7_u32)
      c.insert_result("old")

      d = c.for_dispatch
      d.get(UInt32).should eq(7_u32)
      d.result(String).should be_nil
      d.insert(8_u32)
      d.insert_result("new")

      c.accept_dispatch_result(d)
      c.get(UInt32).should eq(7_u32)
      c.result(String).should eq("new")
    end

    it "MissingToolContext converts to ToolExecutionError" do
      missing = MissingToolContext.new("UInt32")
      error = ToolExecutionError.from_error(missing)
      error.kind.should eq(ToolErrorKind::Other)
      error.message.should contain("UInt32")
    end
  end
end
