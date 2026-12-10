require "json"

module Crig
  module Cassette
    module EffectLog
      # How a replayer compares an incoming request with the recorded one
      # (upstream `RequestCheck`).
      #
      # Payload diagnostics name the first differing field path; hash
      # diagnostics state both hashes. Records retain the full request in either
      # mode.
      enum RequestCheck
        # Compare the payloads as data.
        Payload
        # Compare their stable hashes.
        Hash

        def to_json(json : JSON::Builder) : Nil
          json.string(to_s.downcase)
        end

        # The spelling a stored setting carries.
        def self.parse(value : String) : self
          case value
          when "payload" then Payload
          when "hash"    then Hash
          else                raise Crig::ProviderError.response("unknown request check `#{value}`")
          end
        end
      end
    end
  end
end
