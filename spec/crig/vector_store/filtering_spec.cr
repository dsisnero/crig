require "../../spec_helper"

describe Crig::VectorStore::Filter(JSON::Any) do
  it "matches and orders the named field inside a multi-field document" do
    document = JSON.parse(%({"category":"fruit","price":10,"text":"banana"}))

    filter = Crig::VectorStore::Filter(JSON::Any)
    filter.eq("category", JSON.parse(%("fruit"))).satisfies(document).should be_true
    filter.eq("category", JSON.parse(%("vegetable"))).satisfies(document).should be_false
    filter.gt("price", JSON.parse("5")).satisfies(document).should be_true
    filter.lt("price", JSON.parse("20")).satisfies(document).should be_true
    filter.gt("missing", JSON.parse("1")).satisfies(document).should be_false
    filter.gt("text", JSON.parse("1")).satisfies(document).should be_false
  end

  it "coerces numeric equality exactly and composes leaf filters" do
    filter = Crig::VectorStore::Filter(JSON::Any)

    filter.eq("score", JSON.parse("5")).satisfies(JSON.parse(%({"score":5.0}))).should be_true
    filter.eq("tags", JSON.parse(%(["a","b"]))).satisfies(JSON.parse(%({"tags":["a","b"]}))).should be_true
    filter.eq("tags", JSON.parse(%(["a"]))).satisfies(JSON.parse(%({"tags":["a","b"]}))).should be_false

    large = JSON.parse(%({"id":9007199254740993,"category":"fruit","price":10}))
    filter.gt("id", JSON.parse("9007199254740992")).satisfies(large).should be_true
    filter.gt("id", JSON.parse("9007199254740993")).satisfies(large).should be_false
    filter.lt("id", JSON.parse("9007199254740994")).satisfies(large).should be_true

    filter.eq("category", JSON.parse(%("fruit"))).and_(filter.gt("price", JSON.parse("5"))).satisfies(large).should be_true
    filter.eq("category", JSON.parse(%("vegetable"))).or_(filter.lt("price", JSON.parse("50"))).satisfies(large).should be_true
  end

  it "applies request filters and thresholds and excludes non-finite scores" do
    embedding = Crig::OneOrMany(Crig::Embeddings::Embedding).one(
      Crig::Embeddings::Embedding.new("chunk", [1.0, 0.0, 1.0]),
    )
    zero = Crig::OneOrMany(Crig::Embeddings::Embedding).one(
      Crig::Embeddings::Embedding.new("empty", [0.0, 0.0, 0.0]),
    )
    store = Crig::InMemoryVectorStore(JSON::Any).from_documents_with_ids([
      {"fruit", JSON.parse(%({"category":"fruit","text":"banana"})), embedding},
      {"vegetable", JSON.parse(%({"category":"vegetable","text":"carrot"})), embedding},
      {"degenerate", JSON.parse(%({"category":"fruit","text":"empty"})), zero},
    ])
    index = store.index(FakeEmbeddingModel.new)

    fruit_request = Crig::VectorSearchRequest.builder
      .query("q").samples(10)
      .filter(Crig::Filter.eq("category", JSON.parse(%("fruit"))))
      .build
    index.top_n_ids(fruit_request).map(&.[1]).should eq(["fruit"])

    threshold_request = Crig::VectorSearchRequest.builder.query("q").samples(10).threshold(2.0).build
    index.top_n_ids(threshold_request).should be_empty
  end

  it "converts nested filter leaves and propagates conversion errors" do
    filter_type = Crig::VectorStore::Filter(Int32)
    filter = filter_type
      .eq("a", 1)
      .and_(filter_type.gt("b", 2).or_(filter_type.lt("c", 3)))

    converted = filter.try_interpret { |value| value.to_s }
    converted.kind.and?.should be_true
    converted.lhs.not_nil!.value.should eq("1")
    converted.rhs.not_nil!.lhs.not_nil!.value.should eq("2")
    converted.rhs.not_nil!.rhs.not_nil!.value.should eq("3")

    expect_raises(ArgumentError, "negative values cannot become unsigned") do
      Crig::VectorStore::Filter(Int32).eq("a", -1).try_interpret do |value|
        raise ArgumentError.new("negative values cannot become unsigned") if value < 0
        value.to_u64
      end
    end
  end
end
