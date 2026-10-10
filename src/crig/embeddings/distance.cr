module Crig
  module Embeddings
    module VectorDistance
      # Reduction chunk size. Preserve left-to-right summation within and
      # across chunks to keep floating-point results reproducible.
      private CHUNK_SIZE = 256

      private def chunked_pair_sum(a : Array(Float64), b : Array(Float64), &) : Float64
        a.each_slice(CHUNK_SIZE).zip(b.each_slice(CHUNK_SIZE)).sum do |(a_chunk, b_chunk)|
          a_chunk.zip(b_chunk).sum(0.0) { |x, y| yield x, y }
        end
      end

      private def chunked_unary_sum(a : Array(Float64), &) : Float64
        a.each_slice(CHUNK_SIZE).sum do |chunk|
          chunk.sum(0.0) { |x| yield x }
        end
      end

      def dot_product(other : Embedding) : Float64
        chunked_pair_sum(vec, other.vec) { |x, y| x * y }
      end

      def cosine_similarity(other : Embedding, normalized : Bool) : Float64
        dot = dot_product(other)
        return dot if normalized

        magnitude1 = Math.sqrt(chunked_unary_sum(vec) { |x| x * x })
        magnitude2 = Math.sqrt(chunked_unary_sum(other.vec) { |x| x * x })
        dot / (magnitude1 * magnitude2)
      end

      def angular_distance(other : Embedding, normalized : Bool) : Float64
        # Roundoff can push a valid cosine beyond the domain of acos.
        cosine = cosine_similarity(other, normalized).clamp(-1.0, 1.0)
        Math.acos(cosine) / Math::PI
      end

      def euclidean_distance(other : Embedding) : Float64
        Math.sqrt(chunked_pair_sum(vec, other.vec) { |x, y| (x - y) * (x - y) })
      end

      def manhattan_distance(other : Embedding) : Float64
        chunked_pair_sum(vec, other.vec) { |x, y| (x - y).abs }
      end

      def chebyshev_distance(other : Embedding) : Float64
        vec.zip(other.vec).reduce(0.0_f64) { |acc, (x, y)| Math.max(acc, (x - y).abs) }
      end
    end

    struct Embedding
      include VectorDistance
    end
  end
end
