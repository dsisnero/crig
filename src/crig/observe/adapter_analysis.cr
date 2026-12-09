require "json"

module Crig
  module Observe
    # Analysis-only response metadata (upstream
    # `observe::adapter::AdapterAnalysis`, #2502): volatile diagnostics a
    # comparison strips. Never use an identifier here as an operation join key.
    #
    # Both fields are written, null where the transport stated nothing, so
    # "no allowlisted header" (`{}`) stays distinct from "no header map" (null).
    # The header names are sorted, as the pin's `BTreeMap` is.
    struct AdapterAnalysis
      include JSON::Serializable

      # The provider response identifier, scrubbed and bounded.
      @[JSON::Field(emit_null: true)]
      getter response_id : String?
      # Allowlisted response headers. Nil means the transport supplied no map;
      # an empty map means it supplied no allowlisted values.
      @[JSON::Field(emit_null: true)]
      getter headers : Hash(String, String)?

      def initialize(@response_id : String? = nil, @headers : Hash(String, String)? = nil)
      end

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

      def ==(other : self) : Bool
        @response_id == other.response_id && @headers == other.headers
      end
    end
  end
end
