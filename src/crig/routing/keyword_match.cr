module Crig
  module Routing
    # Deterministic keyword matching (Chronicle's `Routing::KeywordMatch`):
    # a keyword matches a word of the prompt within `max_distance` edits, so
    # a policy written for one spelling still routes a typo, and the same
    # prompt always produces the same matches.
    module KeywordMatch
      # The edits a word may differ by and still match (Chronicle's default).
      DEFAULT_DISTANCE = 1

      # Whether `text` contains any of `keywords`.
      def self.matches?(text : String, keywords : Array(String), max_distance : Int32 = DEFAULT_DISTANCE) : Bool
        return true if keywords.empty?

        words = words(text)
        keywords.any? do |keyword|
          normalized = keyword.downcase
          words.any? { |word| distance(word, normalized, max_distance) <= max_distance }
        end
      end

      # How many of `keywords` the text contains, each keyword counted once.
      def self.match_count(text : String, keywords : Array(String), max_distance : Int32 = DEFAULT_DISTANCE) : Int32
        return 0 if keywords.empty?

        words = words(text)
        keywords.count do |keyword|
          normalized = keyword.downcase
          words.any? { |word| distance(word, normalized, max_distance) <= max_distance }
        end
      end

      # The edit distance between two words, capped at `cap` so a long
      # mismatch stops early (Chronicle's bounded Levenshtein).
      def self.distance(a : String, b : String, cap : Int32) : Int32
        return 0 if a == b
        return a.size if b.empty?
        return b.size if a.empty?
        return cap + 1 if (a.size - b.size).abs > cap

        previous = (0..b.size).to_a
        (1..a.size).each do |i|
          current = [i] of Int32
          (1..b.size).each do |j|
            cost = a[i - 1] == b[j - 1] ? 0 : 1
            current << Math.min(Math.min(current[j - 1] + 1, previous[j] + 1), previous[j - 1] + cost)
          end
          previous = current
          return cap + 1 if previous.min > cap
        end
        previous.last
      end

      private def self.words(text : String) : Array(String)
        text.downcase.split(/[^\p{L}\p{N}_-]+/).reject(&.empty?)
      end
    end
  end
end
