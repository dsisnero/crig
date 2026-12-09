require "json"

module Crig
  module Observe
    # Analysis-only response metadata (upstream
    # `observe::adapter::AdapterAnalysis`, #2502): volatile diagnostics a
    # comparison strips. Never use an identifier here as an operation join key.
    struct AdapterAnalysis
      # The provider response identifier, scrubbed and bounded.
      getter response_id : String?
      # Allowlisted response headers. Nil means the transport supplied no map;
      # an empty map means it supplied no allowlisted values.
      getter headers : Hash(String, String)?

      def initialize(@response_id : String? = nil, @headers : Hash(String, String)? = nil)
      end

      # The analysis's wire form (upstream's derived serde): both fields are
      # written, null where the transport stated nothing — a reader can tell
      # "no allowlisted header" (`{}`) from "no header map" (null).
      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "response_id", @response_id
          if headers = @headers
            json.field "headers" do
              json.object do
                headers.keys.sort!.each do |name|
                  json.field(name, headers[name])
                end
              end
            end
          else
            json.field "headers", nil
          end
        end
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        headers = value["headers"]?.try(&.as_h?).try do |map|
          map.transform_values { |entry| entry.as_s? || raise Crig::ProviderError.response("An analysis header must be a string") }
        end
        new(response_id: value["response_id"]?.try(&.as_s?), headers: headers)
      end

      def ==(other : self) : Bool
        @response_id == other.response_id && @headers == other.headers
      end
    end
  end
end
