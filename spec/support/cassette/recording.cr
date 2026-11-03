require "yaml"
require "uri"
require "json"

module Crig
  module Cassette
    # One cassette: the recorded exchanges of a single provider call, replayed
    # once each (upstream `rig-cassette`'s replay state with the `Unordered`
    # matching policy).
    class Recording
      # The file the recording was read from.
      getter path : String
      getter interactions : Array(Interaction)

      def initialize(@path : String, @interactions : Array(Interaction))
        # Consumption lives here, keyed by position: an `Interaction` is a
        # value, so a flag on it would mutate a copy.
        @consumed = Set(Int32).new
      end

      # Whether a request already answered the interaction at `index`.
      def consumed?(index : Int32) : Bool
        @consumed.includes?(index)
      end

      # Read a cassette file. The httpmock shape is one top-level
      # `when:`/`then:` pair or an `interactions:` list of them, and a cassette
      # that records a call more than once (a transport pair, a retry) states
      # each pair as its own YAML document.
      def self.load(path : String) : self
        text = File.read(path)
        pairs = YAML.parse_all(text).flat_map do |document|
          next [] of Interaction if document.raw.nil?
          if list = document["interactions"]?.try(&.as_a?)
            list.map { |node| Interaction.from_yaml(node) }
          else
            [Interaction.from_yaml(document)]
          end
        end
        raise ParseError.new("cassette #{path} records no interaction") if pairs.empty?

        new(path, pairs)
      rescue error : IO::Error
        raise ParseError.new("cannot read cassette #{path}: #{error.message}")
      rescue error : YAML::ParseException
        raise ParseError.new("cannot parse cassette #{path}: #{error.message}")
      end

      # The cassette's name, as a spec refers to it.
      def name : String
        File.basename(@path, ".yaml")
      end

      # The interactions a request never consumed.
      def unconsumed : Array(Interaction)
        @interactions.each_with_index.reject { |_, index| consumed?(index) }.map { |interaction, _| interaction }.to_a
      end

      def consumed_count : Int32
        @consumed.size
      end

      # Find and consume the first interaction `request` matches. A request
      # nothing matches — including one whose only match was already answered —
      # is an `UnmatchedRequest` naming the cassette and the request.
      def consume(
        method : String,
        resource : String,
        headers : HTTP::Headers,
        body : String?,
      ) : Interaction
        uri = URI.parse(resource)
        path = uri.path.presence || "/"
        query = query_pairs(uri)

        index = @interactions.each_with_index.find do |interaction, position|
          !consumed?(position) && matches?(interaction, method, path, query, headers, body)
        end.try(&.[1])
        unless index
          raise UnmatchedRequest.new(miss_message(method, path, query, headers, body))
        end

        @consumed << index
        @interactions[index]
      end

      # Fail when a session left an interaction unread: a recording consumed in
      # part is a cell that silently stopped covering what it claims to.
      def verify! : Nil
        left = unconsumed
        return if left.empty?

        raise UnconsumedInteractions.new(
          "#{name}: #{left.size} of #{@interactions.size} interaction#{@interactions.size == 1 ? "" : "s"} " \
          "never read (#{left.map { |interaction| "#{interaction.request.method} #{interaction.request.path}" }.join(", ")})"
        )
      end

      private def matches?(
        interaction : Interaction,
        method : String,
        path : String,
        query : Array(Tuple(String, String)),
        headers : HTTP::Headers,
        body : String?,
      ) : Bool
        expected = interaction.request
        mismatch(interaction, method, path, query, headers, body).nil?
      end

      # The first aspect of an interaction a request contradicts, or nil when
      # it matches. A recorded aspect always has to hold: method and path
      # exactly, the query pairs as a multiset, every recorded header present
      # and equal, and the body equal — parsed JSON (key order free) when both
      # sides are JSON, byte-for-byte otherwise.
      private def mismatch(
        interaction : Interaction,
        method : String,
        path : String,
        query : Array(Tuple(String, String)),
        headers : HTTP::Headers,
        body : String?,
      ) : String?
        expected = interaction.request
        return "method #{method} ≠ #{expected.method}" unless method.upcase == expected.method.upcase
        return "path #{path} ≠ #{expected.path}" unless path == expected.path
        unless query.sort == expected.query.sort
          return "query #{query.inspect} ≠ #{expected.query.inspect}"
        end
        expected.headers.each do |name, value|
          actual = headers[name]?
          # The Rust client sends a default `accept: */*`, which Crystal's
          # transport does not; a recorded wildcard therefore asserts nothing
          # (documented divergence). Every other recorded header must hold.
          next if name.downcase == "accept" && value == "*/*"
          return "header #{name} #{actual.inspect} ≠ #{value.inspect}" unless actual == value
        end
        return "body #{snippet(body)} ≠ #{snippet(expected.body)}" unless bodies_match?(expected.body, body)

        nil
      end

      private def bodies_match?(expected : String?, actual : String?) : Bool
        return actual.nil? || actual.empty? unless expected
        return false unless actual

        if (expected_json = json(expected)) && (actual_json = json(actual))
          return expected_json == actual_json
        end

        expected == actual
      end

      private def json(value : String) : JSON::Any?
        JSON.parse(value)
      rescue JSON::ParseException
        nil
      end

      private def query_pairs(uri : URI) : Array(Tuple(String, String))
        uri.query_params.to_a
      end

      private def miss_message(
        method : String,
        path : String,
        query : Array(Tuple(String, String)),
        headers : HTTP::Headers,
        body : String?,
      ) : String
        count = @interactions.size
        reasons = @interactions.each_with_index.compact_map do |interaction, index|
          reason = if consumed?(index)
                     "already answered"
                   else
                     mismatch(interaction, method, path, query, headers, body)
                   end
          reason ? "  ##{index + 1}: #{reason}" : nil
        end

        String.build do |io|
          io << name << ": no unconsumed interaction matches " << method << " " << path
          io << " (" << count << (count == 1 ? " interaction" : " interactions") << ", "
          io << unconsumed.size << " unconsumed)"
          reasons.each { |reason| io << "\n" << reason }
        end
      end

      private def snippet(value : String?) : String
        return "(none)" unless value
        return "(empty)" if value.empty?

        value.size <= 80 ? value : "#{value[0, 77]}..."
      end
    end
  end
end
