require "../../spec_helper"

# The effect row (upstream `effect::EffectRow`, #2538): the handler keys a
# dispatch requires and the effect family it needs each as, ordered by key. It is
# pure data — a requirement a runtime checks against the handlers it has — so it
# is the first piece of the bus this phase owns.
private alias EffectRow = Crig::Effect::EffectRow
private alias EffectFamily = Crig::Effect::EffectFamily
private alias HandlerDescriptor = Crig::Effect::HandlerDescriptor
private alias FamilyDescriptor = Crig::Effect::FamilyDescriptor

private def effect_row(entries : Array(Tuple(String, EffectFamily))) : EffectRow
  EffectRow.of(entries.map { |(key, family)| {Crig::Effect::HandlerKey.from(key), family} })
end

private def descriptor(key : String, family : FamilyDescriptor) : HandlerDescriptor
  HandlerDescriptor.new(Crig::Effect::HandlerKey.from(key), family)
end

private def completion_descriptor(key : String) : HandlerDescriptor
  descriptor(
    key,
    FamilyDescriptor.completion(
      Crig::Completion::ModelRef.new("m"),
      Crig::Completion::ProviderCapabilities.new,
    ),
  )
end

describe "the effect row's algebra" do
  # upstream `a_row_is_checked_against_a_handler_table_and_names_its_first_gap`
  it "checks a row against a handler table and names its first gap" do
    row = effect_row([
      {"a/model:default", EffectFamily::Completion},
      {"a/tool:add#0", EffectFamily::Tool},
    ])
    served = [
      completion_descriptor("a/model:default"),
      descriptor(
        "a/tool:add#0",
        FamilyDescriptor.tool("add", "", JSON.parse("{}")),
      ),
      descriptor("host/note", FamilyDescriptor.custom("n")),
    ]

    row.subset_of?(served).should be_nil

    gap = row.subset_of?(served[0, 1]) || raise "the tool is not served"
    gap.key.should eq(Crig::Effect::HandlerKey.from("a/tool:add#0"))
    gap.needed.should eq(EffectFamily::Tool)
    gap.served.should be_nil
    gap.to_s.should eq("`a/tool:add#0` (tool_call) is not served")

    wrong = [descriptor("a/model:default", FamilyDescriptor.memory)]
    gap = row.subset_of?(wrong) || raise "served as another family"
    gap.served.should eq(EffectFamily::Memory)
    gap.to_s.should eq("`a/model:default` is needed as completion but served as memory")
  end

  # upstream `a_row_diff_names_every_difference`
  it "names every difference between two rows, in key order" do
    this = effect_row([
      {"a", EffectFamily::Completion},
      {"b", EffectFamily::Tool},
    ])
    other = effect_row([
      {"b", EffectFamily::Memory},
      {"c", EffectFamily::Retrieve},
    ])

    this.diff(other).map(&.to_s).should eq([
      "`a` (completion) is missing",
      "`b` is tool_call here and memory there",
      "`c` (retrieve) is extra",
    ])
    this.diff(this).should be_empty
  end

  # upstream serializes a row transparently: a map from key to the family's
  # serde label, which is not the display label (`tool` on the wire, `tool_call`
  # in a message).
  it "answers the table's own questions: insert, replace, remove and read" do
    row = Crig::Effect::EffectRow.new
    row.empty?.should be_true
    row.len.should eq(0)

    key = Crig::Effect::HandlerKey.from("tool:add")
    # The first insert displaces nothing; a second re-names the key and reports
    # what it replaced.
    row.insert(key, Crig::Effect::EffectFamily::Tool).should be_nil
    row.insert(key, Crig::Effect::EffectFamily::Custom).should eq(Crig::Effect::EffectFamily::Tool)
    row.len.should eq(1)
    row.get(key).should eq(Crig::Effect::EffectFamily::Custom)
    row.contains_key?(key).should be_true

    other = Crig::Effect::HandlerKey.from("model:m")
    row.insert_if_absent(other, Crig::Effect::EffectFamily::Completion)
    # An insert-if-absent never re-names a key it finds.
    row.insert_if_absent(other, Crig::Effect::EffectFamily::Custom)
    row.get(other).should eq(Crig::Effect::EffectFamily::Completion)

    row.keys.map(&.to_s).should eq(["model:m", "tool:add"])
    row.iter.size.should eq(2)

    row.remove(key).should eq(Crig::Effect::EffectFamily::Custom)
    row.contains_key?(key).should be_false
    row.empty?.should be_false
  end

  it "writes itself as a map of keys to family labels, in key order" do
    row = effect_row([
      {"b", EffectFamily::Tool},
      {"a", EffectFamily::Completion},
    ])

    row.to_json.should eq(%({"a":"completion","b":"tool"}))
    EffectRow.from_json(%({"b":"tool","a":"completion"})).keys.map(&.as_str).should eq(["a", "b"])
  end

  it "keeps one entry per key, re-naming a key and never duplicating it" do
    row = effect_row([{"a/model:m", EffectFamily::Completion}])

    replaced = row.insert(Crig::Effect::HandlerKey.from("a/model:m"), EffectFamily::Memory)

    replaced.should eq(EffectFamily::Completion)
    row.len.should eq(1)
    row.get(Crig::Effect::HandlerKey.from("a/model:m")).should eq(EffectFamily::Memory)
    row.insert_if_absent(Crig::Effect::HandlerKey.from("a/model:m"), EffectFamily::Tool)
    row.get(Crig::Effect::HandlerKey.from("a/model:m")).should eq(EffectFamily::Memory)
  end
end
