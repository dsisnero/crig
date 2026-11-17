require "../../spec_helper"

# Ported from `effect/tests.rs` and `effect/key.rs` (upstream #2538): a handler
# key is vocabulary, not runtime. It is a transparent string with a readable
# grammar — `owner/kind:label#generation` — whose parts can be read back out and
# written again unchanged for **every** key, canonical or not.
module Crig::Effect
  describe HandlerKey do
    it "is a transparent string" do
      key = HandlerKey.from("tool:add")

      key.as_str.should eq("tool:add")
      key.to_json.should eq(%("tool:add"))
      HandlerKey.from_json(%("tool:add")).should eq(key)
      key.inspect.should eq(%(HandlerKey("tool:add")))
    end

    it "reads a key by its grammar and writes it back" do
      cases = [
        {"golden/tool:add#2", "golden", "tool", "add", 2_u64},
        {"golden/model:default", "golden", "model", "default", nil},
        {"golden/retrieve:tools#0", "golden", "retrieve", "tools", 0_u64},
        {"host/note", "host", nil, "note", nil},
        {"model:fast", nil, "model", "fast", nil},
        {"tool:lookup#7", nil, "tool", "lookup", 7_u64},
        {"memory", nil, nil, "memory", nil},
        {"not-a-model", nil, nil, "not-a-model", nil},
      ] of Tuple(String, String?, String?, String, UInt64?)

      cases.each do |(key, owner, kind, label, generation)|
        parts = HandlerKey.from(key).parts

        parts.owner.should eq(owner), key
        parts.kind.should eq(kind), key
        parts.label.should eq(label), key
        parts.generation.should eq(generation), key
        parts.to_key.should eq(HandlerKey.from(key)), key
        parts.to_s.should eq(key), key
        KeyParts.parse(key).should eq(parts), key
      end

      # A generation is canonical digits after the last `#`; anything else is
      # part of the label.
      odd = HandlerKey.from("host/tool:a#b").parts
      odd.label.should eq("a#b")
      odd.generation.should be_nil
    end

    it "keeps a key whose generation suffix is not canonical" do
      ["00", "01", "0009", "18446744073709551616", "+1", "-1"].each do |suffix|
        key = HandlerKey.from("host/tool:a##{suffix}")
        parts = key.parts

        parts.generation.should be_nil, suffix
        parts.to_key.should eq(key), suffix
        parts.to_s.should eq("host/tool:a##{suffix}"), suffix
      end
    end

    it "builds a family-shaped key for every built-in family" do
      model_key("fast").as_str.should eq("model:fast")
      tool_key("add").as_str.should eq("tool:add")
      embed_key("default").as_str.should eq("embed:default")
      rerank_key("default").as_str.should eq("rerank:default")
      memory_key("notes").as_str.should eq("memory:notes")
      retrieve_key("tools").as_str.should eq("retrieve:tools")

      tool_key("add").parts.kind.should eq("tool")
      tool_key("add").parts.label.should eq("add")
    end
  end
end
