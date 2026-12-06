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

    it "require missing names the key it looked for" do
      error = expect_raises(ToolContextError::Missing) do
        ToolContext.new.require(UInt32)
      end

      error.key.should eq("UInt32")
      error.source.should be_nil
      error.message.to_s.should contain("`UInt32`")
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

    it "a context error converts to a ToolExecutionError that keeps it as its source" do
      missing = ToolContextError::Missing.new("UInt32")
      error = ToolExecutionError.from_error(missing)
      error.kind.should eq(ToolErrorKind::Other)
      error.message.should contain("UInt32")
      error.source.should be(missing)
    end

    # Upstream `context/tests.rs::decode_failure_keeps_the_serde_error_as_its_source`:
    # a slot holding another shape is a decode failure whose cause stays
    # reachable, not a silent nil.
    it "keeps the decode failure as its source" do
      context = ToolContext.new
      context.initialize_with_inbound({"ContextCounter" => %("not a number")})

      error = expect_raises(ToolContextError::Decode) do
        context.require(ContextCounter)
      end

      error.key.should eq("ContextCounter")
      error.source.should_not be_nil
      error.source.not_nil!.should be_a(JSON::SerializableError)
      error.source.not_nil!.message.to_s.should contain("Expected BeginObject but was String")

      # The read half reports it too; absence is still nil.
      expect_raises(ToolContextError::Decode) { context.get(ContextCounter) }
      context.get(String).should be_nil
    end

    # Upstream `context/migrated_tests.rs::unencodable_value_is_an_error_not_a_panic`:
    # a value with no JSON form fails the write and leaves the slot unwritten.
    it "reports an unencodable value and leaves the slot unwritten" do
      context = ToolContext.new
      error = expect_raises(ToolContextError::Encode) do
        context.insert(UnencodableValue.new)
      end

      error.key.should eq("UnencodableValue")
      error.source.should_not be_nil
      context.contains?(UnencodableValue).should be_false
      context.empty?.should be_true
    end

    # Upstream `context/tests.rs::context_round_trips_through_serde` and
    # `migrated_tests.rs::empty_context_is_default_and_serializes_empty`: the
    # context is a document, `{}` when empty.
    it "round trips through its document, and an empty context is an empty object" do
      context = ToolContext.new
      context.insert(42_u32)
      context.insert_result("request-1")

      restored = ToolContext.from_json(context.to_json)
      restored.should eq(context)
      restored.get(UInt32).should eq(42_u32)
      restored.result(String).should eq("request-1")

      ToolContext.new.to_json.should eq("{}")
      ToolContext.from_json("{}").empty?.should be_true
    end

    # Upstream `context/migrated_tests.rs::many_distinct_types_round_trip`.
    it "holds many distinct types beside each other" do
      context = ToolContext.new
      context.insert(1_u8)
      context.insert(2_u16)
      context.insert(3_u32)
      context.insert("four")

      context.get(UInt8).should eq(1_u8)
      context.get(UInt16).should eq(2_u16)
      context.get(UInt32).should eq(3_u32)
      context.get(String).should eq("four")
    end

    # Upstream `context/tests.rs::insert_replaces_an_undecodable_displaced_value_and_returns_none`:
    # a differently shaped displaced value is replaced successfully rather than
    # undoing the write.
    it "replaces a displaced value that does not decode and answers nil" do
      context = ToolContext.new
      context.initialize_with_inbound({"ContextCounter" => %("not a number")})

      context.insert(ContextCounter.new(7_u32)).should be_nil
      context.get(ContextCounter).should eq(ContextCounter.new(7_u32))
    end
  end
end

# A typed slot value, as upstream's `Counter(u32)` newtype.
private struct ContextCounter
  include JSON::Serializable

  getter n : UInt32

  def initialize(@n : UInt32)
  end
end

# A value with no JSON form: the write half's failure path.
private struct UnencodableValue
  include JSON::Serializable

  getter note : String

  def initialize(@note : String = "no JSON form")
  end

  def to_json(json : JSON::Builder) : Nil
    raise "a value with no JSON form"
  end
end
