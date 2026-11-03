require "yaml"
require "base64"

module Crig
  module Cassette
    # One recorded exchange: the request the provider saw and the reply it sent
    # (upstream `rig-cassette`'s `ReplayInteraction`). The recording is the
    # httpmock YAML shape, `when:` / `then:`.
    struct Interaction
      # The request as recorded: its method, path, query pairs, header subset
      # and body.
      struct Request
        getter method : String
        getter path : String
        getter query : Array(Tuple(String, String))
        getter headers : Array(Tuple(String, String))
        getter body : String?

        def initialize(
          @method : String,
          @path : String,
          @query : Array(Tuple(String, String)) = [] of Tuple(String, String),
          @headers : Array(Tuple(String, String)) = [] of Tuple(String, String),
          @body : String? = nil,
        )
        end
      end

      # The reply that was recorded for it.
      struct Response
        getter status : Int32
        getter headers : Array(Tuple(String, String))
        getter body : String

        def initialize(
          @status : Int32,
          @headers : Array(Tuple(String, String)) = [] of Tuple(String, String),
          @body : String = "",
        )
        end

        # Whether the recorded body is an event stream, which the transport
        # frames as one.
        def content_type : String?
          @headers.find { |name, _| name.downcase == "content-type" }.try(&.[1])
        end
      end

      getter request : Request
      getter response : Response

      def initialize(@request : Request, @response : Response)
      end

      # Decode one `when:`/`then:` pair.
      def self.from_yaml(node : YAML::Any) : self
        when_node = node["when"]? || raise ParseError.new("an interaction needs `when`")
        then_node = node["then"]? || raise ParseError.new("an interaction needs `then`")

        method = when_node["method"]?.try(&.as_s?) || raise ParseError.new("an interaction's `when` needs `method`")
        path = when_node["path"]?.try(&.as_s?) || raise ParseError.new("an interaction's `when` needs `path`")

        new(
          Request.new(
            method: method,
            path: path,
            query: pairs(when_node["query_param"]?),
            headers: headers(when_node["header"]?),
            body: body(when_node),
          ),
          Response.new(
            status: then_node["status"]?.try(&.as_i?) || 200,
            headers: headers(then_node["header"]?),
            body: body(then_node) || "",
          ),
        )
      end

      private def self.pairs(node : YAML::Any?) : Array(Tuple(String, String))
        return [] of Tuple(String, String) unless array = node.try(&.as_a?)

        array.compact_map do |entry|
          name = entry["name"]?.try(&.as_s?)
          value = entry["value"]?.try(&.as_s?) || ""
          {name, value} if name
        end
      end

      private def self.headers(node : YAML::Any?) : Array(Tuple(String, String))
        pairs(node)
      end

      # A recorded body, decoded when the recording marked it base64 (binary
      # replies such as audio).
      private def self.body(node : YAML::Any) : String?
        body = node["body"]?.try(&.as_s?)
        return unless body

        if node["body_encoding"]?.try(&.as_s?) == "base64"
          String.new(Base64.decode(body))
        else
          body
        end
      end
    end
  end
end
