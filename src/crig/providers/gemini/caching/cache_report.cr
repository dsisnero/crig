require "json"

module Crig
  module Providers
    module Gemini
      module Caching
        # What the book's caches did and cost, for pricing a run (upstream
        # `caching::CacheReport`). Creation is billed like input (`tokens` ×
        # input price); storage is `token_hours` × the storage price.
        #
        # Upstream derives serde on it, so a host can store a run's report and
        # price it later. A report writes every field the derive names, `reads`
        # as a name-keyed object (a `BTreeMap` there, so sorted) and each live
        # cache as a `Lease`. Every field is required when reading one back:
        # `Default` is how a book starts, not how a stored report deserializes.
        class CacheReport
          # Every cache created, in order.
          getter created : Array(CreatedCache)
          # How many requests read each cache, by name.
          getter reads : Hash(String, UInt64)
          # Caches the book deleted, by name.
          getter retired : Array(String)
          # Caches that answered 403 and were forgotten, by name.
          getter lost : Array(String)
          # Σ tokens × hours each cache lived, until it was deleted, lost or
          # expired, or until now for a live one.
          property token_hours : Float64
          # The caches still live.
          property live : Array(Lease)

          def initialize(
            @created : Array(CreatedCache) = [] of CreatedCache,
            @reads : Hash(String, UInt64) = {} of String => UInt64,
            @retired : Array(String) = [] of String,
            @lost : Array(String) = [] of String,
            @token_hours : Float64 = 0.0,
            @live : Array(Lease) = [] of Lease,
          )
          end

          # The book's caches as billed beside the calls: every created token as
          # a cache write (priced at the input price) and the storage hours. Add
          # it to the calls' `CacheCost.from_usage` to price a run.
          def to_cache_cost : Crig::Completion::CacheCost
            writes = @created.reduce(0_u64) do |sum, cache|
              Crig::Completion::Usage.saturated(sum, cache.tokens)
            end
            Crig::Completion::CacheCost.new(
              cache_writes: writes,
              storage_token_hours: @token_hours,
            )
          end

          # The report as the derived serializer writes it.
          def to_json(json : JSON::Builder) : Nil
            json.object do
              json.field("created") do
                json.array { @created.each(&.to_json(json)) }
              end
              json.field("reads") do
                json.object do
                  @reads.to_a.sort_by!(&.first).each do |(name, count)|
                    json.field(name, count)
                  end
                end
              end
              json.field("retired") do
                json.array { @retired.each { |name| json.string(name) } }
              end
              json.field("lost") do
                json.array { @lost.each { |name| json.string(name) } }
              end
              json.field("token_hours", @token_hours)
              json.field("live") do
                json.array { @live.each(&.to_json(json)) }
              end
            end
          end

          # A stored report. Every field the derive names is required.
          def self.from_json(json : String) : self
            object = JSON.parse(json).as_h?
            unless object
              raise JSON::ParseException.new("a cache report is an object", 0, 0)
            end

            reads = {} of String => UInt64
            reads_field(object).each do |name, count|
              value = count.as_i64? || count.as_s?.try(&.to_u64?)
              unless value && value >= 0
                raise JSON::ParseException.new("a cache report read count is not a number", 0, 0)
              end
              reads[name] = value.to_u64
            end

            new(
              created: array_field(object, "created").map { |entry| CreatedCache.from_json(entry.to_json) },
              reads: reads,
              retired: array_field(object, "retired").map do |entry|
                entry.as_s? || raise JSON::ParseException.new("a retired cache name is not a string", 0, 0)
              end,
              lost: array_field(object, "lost").map do |entry|
                entry.as_s? || raise JSON::ParseException.new("a lost cache name is not a string", 0, 0)
              end,
              token_hours: float_field(object),
              live: array_field(object, "live").map { |entry| Lease.from_json(entry.to_json) },
            )
          end

          # A report nested in a host's own document.
          def self.new(pull : JSON::PullParser)
            from_json(pull.read_raw)
          end

          private def self.array_field(object : Hash(String, JSON::Any), key : String) : Array(JSON::Any)
            object[key]?.try(&.as_a?) ||
              raise JSON::ParseException.new("a cache report carries no #{key}", 0, 0)
          end

          private def self.reads_field(object : Hash(String, JSON::Any)) : Hash(String, JSON::Any)
            object["reads"]?.try(&.as_h?) ||
              raise JSON::ParseException.new("a cache report carries no reads", 0, 0)
          end

          private def self.float_field(object : Hash(String, JSON::Any)) : Float64
            value = object["token_hours"]?.try(&.as_f?)
            unless value
              raise JSON::ParseException.new("a cache report carries no token_hours", 0, 0)
            end
            value
          end
        end
      end
    end
  end
end
