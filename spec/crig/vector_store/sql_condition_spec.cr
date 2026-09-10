require "../../spec_helper"

describe Crig::VectorStore::SqlCondition(String) do
  it "renders predicates and binds parameters left to right" do
    condition = Crig::VectorStore::SqlCondition(String)
      .binary("price", ">=", "$", "10")
      .and_(Crig::VectorStore::SqlCondition(String).list("kind", "IN", "$", ["fruit", "vegetable"]))
      .or_(Crig::VectorStore::SqlCondition(String).raw("archived = false").not_)

    condition.condition.should eq("((price >= $) AND (kind IN ($, $))) OR (NOT (archived = false))")
    condition.params.should eq(["10", "fruit", "vegetable"])
    condition.into_parts.should eq({"((price >= $) AND (kind IN ($, $))) OR (NOT (archived = false))", ["10", "fruit", "vegetable"]})
  end
end
