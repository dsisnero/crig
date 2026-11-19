require "../vector_store"

module Crig
  module Effect
    # A retrieval (upstream `effect::RetrieveQuery`, #2538): the transcription of
    # a `VectorStoreIndex` search over the dynamic filter, tagged `query` with the
    # search under `req`. The typed result parameter of `top_n<T>` stays on the
    # client side.
    struct RetrieveQuery
      enum Kind
        TopN
        TopNIds
      end

      getter kind : Kind
      getter request : Crig::VectorSearchRequest

      def initialize(@kind : Kind, @request : Crig::VectorSearchRequest)
      end

      # The scored documents.
      def self.top_n(request : Crig::VectorSearchRequest) : self
        new(Kind::TopN, request)
      end

      # The scored ids only.
      def self.top_n_ids(request : Crig::VectorSearchRequest) : self
        new(Kind::TopNIds, request)
      end

      def top_n? : Bool
        @kind.top_n?
      end

      def top_n_ids? : Bool
        @kind.top_n_ids?
      end

      # The form's wire spelling (upstream's
      # `#[serde(tag = "query", rename_all = "snake_case")]`).
      def to_wire : String
        case @kind
        in .top_n?     then "top_n"
        in .top_n_ids? then "top_n_ids"
        end
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "query", to_wire
          json.field "req" { @request.to_json(json) }
        end
      end

      # A read-back restores the form the tag names; one this build does not know,
      # or one without its search, is a parse failure rather than an empty query.
      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        tag = value["query"]?.try(&.as_s?)
        raise "A retrieval requires its query tag" if tag.nil?

        request = value["req"]?
        raise "A retrieval requires its search under req" if request.nil?

        case tag
        when "top_n"     then top_n(Crig::VectorSearchRequest.from_json_value(request))
        when "top_n_ids" then top_n_ids(Crig::VectorSearchRequest.from_json_value(request))
        else
          raise JSON::ParseException.new("Unknown retrieval query: #{tag.inspect}", 0, 0)
        end
      end
    end
  end
end
