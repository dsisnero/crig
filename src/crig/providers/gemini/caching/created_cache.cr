require "json"

module Crig
  module Providers
    module Gemini
      module Caching
        # One cache the book created (upstream `caching::CreatedCache`), which a
        # stored report carries: upstream derives serde on it, so a host can read
        # one back.
        struct CreatedCache
          include JSON::Serializable

          # `cachedContents/<id>`.
          getter name : String
          # Its size, as Gemini counted it.
          getter tokens : UInt64
          # Unix seconds.
          getter at : UInt64

          def initialize(@name : String, @tokens : UInt64, @at : UInt64)
          end
        end
      end
    end
  end
end
