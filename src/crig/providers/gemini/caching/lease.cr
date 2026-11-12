module Crig
  module Providers
    module Gemini
      module Caching
        # One cache a book holds (upstream `caching::Lease`): the resource it
        # names, the prefix it covers, and how long it lives. A checkpoint
        # stores these beside a run so a resumed one can read the cache instead
        # of creating another.
        struct Lease
          include JSON::Serializable

          # `cachedContents/<id>`.
          getter name : String
          # Hex SHA-256 of the prefix the cache holds; its first
          # `SHORT_DIGEST_LENGTH` characters end the cache's display name.
          getter digest : String
          # How many contents the cache holds.
          getter covers : Int32
          # Its size, as Gemini counted it when it was created.
          getter tokens : UInt64
          # Unix seconds. The book pushes this back when it extends a cache.
          property expires_at : UInt64
          # The model the cache belongs to.
          getter model : String

          def initialize(
            @name : String,
            @digest : String,
            @covers : Int32,
            @tokens : UInt64,
            @expires_at : UInt64,
            @model : String,
          )
          end
        end
      end
    end
  end
end
