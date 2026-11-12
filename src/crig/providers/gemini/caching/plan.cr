module Crig
  module Providers
    module Gemini
      module Caching
        # What one request reads, creates, retires and extends (upstream
        # `caching::Plan`). The transport applies it; the book decides it.
        class Plan
          # The cache whose contents this request may skip, if any.
          property read : Lease?
          # A cache worth creating now, if any.
          property create : Create?
          # Conversation caches nobody reads any more.
          getter retire : Array(Lease)
          # A cache whose expiry should be pushed back, with its new TTL.
          property extend : Extension?
          # The line this request belongs to.
          getter line : String
          # The calibrated estimate of what a cache could hold here.
          getter coverable : UInt64

          def initialize(
            @read : Lease? = nil,
            @create : Create? = nil,
            @retire : Array(Lease) = [] of Lease,
            @extend : Extension? = nil,
            @line : String = "",
            @coverable : UInt64 = 0_u64,
          )
          end
        end

        # A cache the book decided to create (upstream `caching::Create`).
        struct Create
          # How many contents it holds; 0 caches only the prefix.
          getter covers : Int32
          getter digest : String
          getter ttl_secs : UInt64
          # Uncalibrated bytes/4 estimate of what the cache holds.
          getter estimate : UInt64
          # The calibrated estimate the plan used.
          getter expected : UInt64
          # The cache this one replaces, when it rolls a conversation's line.
          getter replaces : Lease?

          def initialize(
            @covers : Int32,
            @digest : String,
            @ttl_secs : UInt64,
            @estimate : UInt64,
            @expected : UInt64,
            @replaces : Lease? = nil,
          )
          end
        end

        # A cache whose expiry is pushed back, and to what (upstream
        # `Plan::extend`'s `(Lease, u64)`).
        struct Extension
          getter lease : Lease
          getter ttl_secs : UInt64

          def initialize(@lease : Lease, @ttl_secs : UInt64)
          end
        end
      end
    end
  end
end
