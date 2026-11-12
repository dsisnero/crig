module Crig
  module Providers
    module Gemini
      module Caching
        # Something that happened to a cache (upstream `caching::CacheEvent`, a
        # tagged enum there). The fields each kind carries are the ones its name
        # says; the rest stay nil.
        struct CacheEvent
          enum Kind
            # A cache was created.
            Created
            # The book deleted a cache it no longer needs.
            Retired
            # A cache answered 403 when a request named it, and was forgotten.
            Lost
            # A cache's expiry was pushed back.
            Extended
            # Gemini refused to create a cache; the request went out without it.
            CreateFailed
          end

          getter kind : Kind
          # `cachedContents/<id>`, for every kind but a failed creation.
          getter name : String?
          # The cache's size, as Gemini counted it (`Created`).
          getter tokens : UInt64?
          # The book's estimate of its size before creating it (`Created`).
          getter estimated : UInt64?
          # How many contents it holds (`Created`).
          getter covers : Int32?
          # Its TTL in seconds (`Created`).
          getter ttl_secs : UInt64?
          # The new expiry, Unix seconds (`Extended`).
          getter expires_at : UInt64?
          # The HTTP status, when there was one (`CreateFailed`).
          getter status : Int32?
          # Gemini's message (`CreateFailed`).
          getter message : String?
          # Unix seconds.
          getter at : UInt64

          private def initialize(
            @kind : Kind,
            @at : UInt64,
            @name : String? = nil,
            @tokens : UInt64? = nil,
            @estimated : UInt64? = nil,
            @covers : Int32? = nil,
            @ttl_secs : UInt64? = nil,
            @expires_at : UInt64? = nil,
            @status : Int32? = nil,
            @message : String? = nil,
          )
          end

          def self.created(
            name : String,
            tokens : UInt64,
            estimated : UInt64,
            covers : Int32,
            ttl_secs : UInt64,
            at : UInt64,
          ) : self
            new(Kind::Created, at, name: name, tokens: tokens, estimated: estimated,
              covers: covers, ttl_secs: ttl_secs)
          end

          def self.retired(name : String, at : UInt64) : self
            new(Kind::Retired, at, name: name)
          end

          def self.lost(name : String, at : UInt64) : self
            new(Kind::Lost, at, name: name)
          end

          def self.extended(name : String, expires_at : UInt64, at : UInt64) : self
            new(Kind::Extended, at, name: name, expires_at: expires_at)
          end

          def self.create_failed(status : Int32?, message : String, at : UInt64) : self
            new(Kind::CreateFailed, at, status: status, message: message)
          end
        end
      end
    end
  end
end
