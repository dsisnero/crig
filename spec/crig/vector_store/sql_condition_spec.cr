require "../../spec_helper"

private alias Condition = Crig::VectorStore::SqlCondition(Int32)

describe Crig::VectorStore::SqlCondition(Int32) do
  it "renders predicates and binds parameters left to right" do
    condition = Crig::VectorStore::SqlCondition(String)
      .binary("price", ">=", "$", "10")
      .and_(Crig::VectorStore::SqlCondition(String).list("kind", "IN", "$", ["fruit", "vegetable"]))
      .or_(Crig::VectorStore::SqlCondition(String).raw("archived = false").not_)

    condition.condition.should eq("((price >= $) AND (kind IN ($, $))) OR (NOT (archived = false))")
    condition.params.should eq(["10", "fruit", "vegetable"])
    condition.into_parts.should eq({"((price >= $) AND (kind IN ($, $))) OR (NOT (archived = false))", ["10", "fruit", "vegetable"]})
  end

  # Upstream `vector_store/request/tests.rs::sql_condition_renders_only_constructor_placeholders`:
  # only the tokens a constructor emitted are rewritten. A key or raw text that
  # happens to contain the placeholder character is copied verbatim.
  it "renders only the placeholders its constructors emitted" do
    condition = Condition.binary("doc->>'$a'", "=", "$", 1)
      .and_(Condition.raw("col$ is null").not_)
      .or_(Condition.list("id", "IN", "$", [2, 3]))
      .and_(Condition.between("n$", "$", 4, 5))
      .and_(Condition.range("m", "$", 6, 7))

    condition.render_placeholders { |index| "$#{index + 10}" }.should eq(
      "((((doc->>'$a' = $10) AND (NOT (col$ is null))) OR (id IN ($11, $12))) " \
      "AND (n$ between $13 and $14)) AND (m >= $15 AND m <= $16)",
    )
    condition.params.should eq([1, 2, 3, 4, 5, 6, 7])
  end

  # Upstream `vector_store/request/tests.rs::sql_condition_keeps_placeholders_through_serde`:
  # a document read back records the same ranges, so a restored condition still
  # rewrites only its own placeholders. An empty list renders `(id IN ())`.
  it "keeps its placeholders through its document" do
    condition = Condition.binary("k$", "=", "$", 1)
      .and_(Condition.list("id", "IN", "$", [] of Int32))

    restored = Condition.from_json(condition.to_json)
    restored.should eq(condition)
    restored.condition.should eq("(k$ = $) AND (id IN ())")
    restored.render_placeholders { |_| "?" }.should eq("(k$ = ?) AND (id IN ())")
  end
end
