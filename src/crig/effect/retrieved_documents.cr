module Crig
  module Effect
    # The answer to a retrieval (upstream `effect::RetrievedDocuments`, #2538),
    # tagged `retrieved` with the pairs under `results`: a scored answer carries
    # `(score, id, document)` triples and an id answer `(score, id)` pairs.
    struct RetrievedDocuments
      enum Kind
        Scored
        Ids
      end

      getter kind : Kind
      getter scored : Array(Tuple(Float64, String, JSON::Any))?
      getter ids : Array(Tuple(Float64, String))?

      def initialize(@kind : Kind, @scored : Array(Tuple(Float64, String, JSON::Any))? = nil, @ids : Array(Tuple(Float64, String))? = nil)
      end

      # Scored documents: `(score, id, document)`.
      def self.scored(pairs : Array(Tuple(Float64, String, JSON::Any))) : self
        new(Kind::Scored, scored: pairs)
      end

      # Scored ids: `(score, id)`.
      def self.ids(pairs : Array(Tuple(Float64, String))) : self
        new(Kind::Ids, ids: pairs)
      end

      def to_wire : String
        case @kind
        in .scored? then "scored"
        in .ids?    then "ids"
        end
      end

      # The fields this answer contributes to `Outcome`'s envelope: the
      # `retrieved` tag and the pairs under `results` (upstream's serde is
      # flattened there, so the two writers agree).
      def write_fields(json : JSON::Builder) : Nil
        json.field "retrieved", to_wire
        json.field "results" do
          json.array do
            case @kind
            in .scored?
              (@scored || [] of Tuple(Float64, String, JSON::Any)).each do |(score, id, document)|
                json.array do
                  json.number(score)
                  json.string(id)
                  document.to_json(json)
                end
              end
            in .ids?
              (@ids || [] of Tuple(Float64, String)).each do |(score, id)|
                json.array do
                  json.number(score)
                  json.string(id)
                end
              end
            end
          end
        end
      end

      def to_json(json : JSON::Builder) : Nil
        json.object { write_fields(json) }
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        tag = value["retrieved"]?.try(&.as_s?) || raise "RetrievedDocuments requires a retrieved tag"
        pairs = value["results"]?.try(&.as_a?) || raise "RetrievedDocuments requires its results"
        case tag
        when "scored"
          scored(
            pairs.map do |pair|
              triple = pair.as_a
              {triple[0].as_f, triple[1].as_s, triple[2]}
            end,
          )
        when "ids"
          ids(pairs.map { |pair| {pair.as_a[0].as_f, pair.as_a[1].as_s} })
        else
          raise Crig::ProviderError.response("Unknown retrieved documents form: #{tag}")
        end
      end
    end
  end
end
