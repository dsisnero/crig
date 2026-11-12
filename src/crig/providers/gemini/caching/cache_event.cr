module Crig
  module Providers
    module Gemini
      module Caching
        # Something that happened to a cache (upstream `caching::CacheEvent`, a
        # tagged enum there). The fields each kind carries are the ones its name
        # says; the rest stay nil.
        #
        # Upstream derives serde on it, so a host can log a run or store its
        # events. It writes the way that derive does: an externally tagged enum,
        # the variant name as the object's only key and the fields under their
        # snake_case names. An absent `status` is written as null, since a
        # missing `Option` is null rather than skipped.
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

          # The event as the derived serializer writes it.
          def to_json(json : JSON::Builder) : Nil
            json.object do
              json.field(@kind.to_s) do
                json.object do
                  case @kind
                  in .created?
                    json.field("name", @name)
                    json.field("tokens", @tokens)
                    json.field("estimated", @estimated)
                    json.field("covers", @covers)
                    json.field("ttl_secs", @ttl_secs)
                    json.field("at", @at)
                  in .retired?
                    json.field("name", @name)
                    json.field("at", @at)
                  in .lost?
                    json.field("name", @name)
                    json.field("at", @at)
                  in .extended?
                    json.field("name", @name)
                    json.field("expires_at", @expires_at)
                    json.field("at", @at)
                  in .create_failed?
                    json.field("status", @status)
                    json.field("message", @message)
                    json.field("at", @at)
                  end
                end
              end
            end
          end

          # A stored or logged event. One kind per object: its name is the key
          # and the fields it carries are the value, and a field a kind states
          # is required unless it is the status a failed creation may lack.
          def self.from_json(json : String) : self
            object = JSON.parse(json).as_h?
            unless object && object.size == 1
              raise JSON::ParseException.new("a cache event carries exactly one kind", 0, 0)
            end

            tag, value = object.first
            body = value.as_h?
            unless body
              raise JSON::ParseException.new("the cache event #{tag} carries no fields", 0, 0)
            end

            case tag
            when "Created"
              created(
                name: string_field(body, "name", tag),
                tokens: uint_field(body, "tokens", tag),
                estimated: uint_field(body, "estimated", tag),
                covers: uint_field(body, "covers", tag).to_i32,
                ttl_secs: uint_field(body, "ttl_secs", tag),
                at: uint_field(body, "at", tag),
              )
            when "Retired"
              retired(string_field(body, "name", tag), uint_field(body, "at", tag))
            when "Lost"
              lost(string_field(body, "name", tag), uint_field(body, "at", tag))
            when "Extended"
              extended(
                string_field(body, "name", tag),
                uint_field(body, "expires_at", tag),
                uint_field(body, "at", tag),
              )
            when "CreateFailed"
              create_failed(
                status_field(body, tag),
                string_field(body, "message", tag),
                uint_field(body, "at", tag),
              )
            else
              raise JSON::ParseException.new("unknown cache event #{tag}", 0, 0)
            end
          end

          # An event nested in a host's own document.
          def self.new(pull : JSON::PullParser)
            from_json(pull.read_raw)
          end

          private def self.string_field(
            body : Hash(String, JSON::Any),
            key : String,
            tag : String,
          ) : String
            body[key]?.try(&.as_s?) ||
              raise JSON::ParseException.new("the cache event #{tag} carries no #{key}", 0, 0)
          end

          private def self.uint_field(
            body : Hash(String, JSON::Any),
            key : String,
            tag : String,
          ) : UInt64
            value = body[key]?.try(&.as_i64?)
            unless value && value >= 0
              raise JSON::ParseException.new("the cache event #{tag} carries no #{key}", 0, 0)
            end
            value.to_u64
          end

          # A failed creation's status is the one field a kind may lack.
          private def self.status_field(body : Hash(String, JSON::Any), tag : String) : Int32?
            raw = body["status"]?
            return if raw.nil? || raw.raw.nil?

            value = raw.as_i?
            unless value
              raise JSON::ParseException.new("the cache event #{tag} carries no status", 0, 0)
            end
            value.to_i32
          end
        end
      end
    end
  end
end
