require "../../spec_helper"

def embeddings
  {
    Crig::Embeddings::Embedding.new("test", [1.0, 2.0, 3.0]),
    Crig::Embeddings::Embedding.new("test", [1.0, 5.0, 7.0]),
  }
end

describe "Embedding vector distance" do
  it "computes dot product" do
    e1, e2 = embeddings
    e1.dot_product(e2).should eq(32.0)
  end

  it "computes cosine similarity" do
    e1, e2 = embeddings
    e1.cosine_similarity(e2, false).should eq(0.9875414397573881)
  end

  it "computes angular distance" do
    e1, e2 = embeddings
    e1.angular_distance(e2, false).should eq(0.0502980301830343)
  end

  it "handles rounded cosine endpoints" do
    same = Crig::Embeddings::Embedding.new("same", [1.0, 1.0, 1.0])
    opposite = Crig::Embeddings::Embedding.new("opposite", [-1.0, -1.0, -1.0])

    same.angular_distance(same, false).should eq(0.0)
    same.angular_distance(opposite, false).should eq(1.0)
  end

  it "computes euclidean distance" do
    e1, e2 = embeddings
    e1.euclidean_distance(e2).should eq(5.0)
  end

  it "computes manhattan distance" do
    e1, e2 = embeddings
    e1.manhattan_distance(e2).should eq(7.0)
  end

  it "computes chebyshev distance" do
    e1, e2 = embeddings
    e1.chebyshev_distance(e2).should eq(4.0)
  end

  it "produces the same bits on every run, summing in fixed chunks" do
    a_vec = (0...5000).map { |i| ((i * 7919) % 1000).to_f64 / 997.0 - 0.5 }
    b_vec = (0...5000).map { |i| ((i * 104729) % 1000).to_f64 / 991.0 - 0.5 }
    a = Crig::Embeddings::Embedding.new("a", a_vec)
    b = Crig::Embeddings::Embedding.new("b", b_vec)

    first = {a.dot_product(b), a.cosine_similarity(b, false), a.euclidean_distance(b), a.manhattan_distance(b)}
    64.times do
      again = {a.dot_product(b), a.cosine_similarity(b, false), a.euclidean_distance(b), a.manhattan_distance(b)}
      first.zip(again) { |x, y| x.unsafe_as(Int64).should eq(y.unsafe_as(Int64)) }
    end

    reference = a_vec.each_slice(256).zip(b_vec.each_slice(256)).sum do |(ca, cb)|
      ca.zip(cb).sum(0.0) { |x, y| x * y }
    end
    a.dot_product(b).unsafe_as(Int64).should eq(reference.unsafe_as(Int64))
  end
end
