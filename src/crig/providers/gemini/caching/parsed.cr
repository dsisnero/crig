module Crig
  module Providers
    module Gemini
      module Caching
        # A `generateContent` body taken apart for caching (upstream
        # `caching::Parsed`), with every field kept as its **exact bytes**: the
        # digest and the cache body are built from them, so the parse must not
        # normalize whitespace or key order the way a re-serialization would.
        struct Parsed
          # Every other top-level field, in order.
          getter rest : Array(Tuple(String, String))
          # `systemInstruction`, `tools` and `toolConfig`, in that fixed order,
          # when present and not `null`.
          getter prefix : Array(String?)
          getter contents : Array(String)
          # Whether the request already names a cache.
          getter? has_cached_content : Bool

          def initialize(
            @rest : Array(Tuple(String, String)) = [] of Tuple(String, String),
            @prefix : Array(String?) = [nil, nil, nil],
            @contents : Array(String) = [] of String,
            @has_cached_content : Bool = false,
          )
          end

          def prefix_size : Int32
            @prefix.size
          end
        end
      end
    end
  end
end
