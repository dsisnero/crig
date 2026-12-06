module Crig
  module Providers
    module Gemini
      module Caching
        # The record of the caches a set of models reads (upstream
        # `caching::CacheBook`): leases by digest, lifetimes by name, the lines
        # each conversation rolls along, and the events and costs they produced.
        #
        # Share one book between every model that should share caches — a
        # sub-agent on the same prefix, a resumed run and its successor. What to
        # read, create, retire and extend is decided from the request bytes
        # (`plan`), never from a model name.
        class CacheBook
          # The longest TTL the book gives a cache: past about 81 minutes between
          # reads, storage costs more than a cached read saves at the default
          # prices.
          MAX_TTL_SECS = 81_u64 * 60_u64
          # A cache is used only with more than this many seconds left.
          EXPIRY_MARGIN_SECS = 5_u64
          # A conversation cache unread for this long, or three times its line's
          # longest gap if longer, belongs to a conversation that moved on.
          MIN_IDLE_SECS = 60_u64

          # Seconds since the Unix epoch.
          alias Clock = Proc(UInt64)

          # One conversation's line: the premium it has paid, how well implicit
          # caching serves it, and when it last rolled.
          class Line
            # Premium tokens: cacheable input paid at full price, weighted by
            # `1 - cached_ratio`, since the line last rolled.
            property premium : Float64
            # EWMA of implicit coverage on inline calls big enough for it.
            property implicit : Float64?
            property rolled_at : UInt64
            property last_call : UInt64?
            property longest_gap : UInt64
            # Coverable size at the last refused creation: no retry until the
            # line grows past it.
            property failed_at : UInt64?

            def initialize(
              @premium : Float64 = 0.0,
              @implicit : Float64? = nil,
              @rolled_at : UInt64 = 0_u64,
              @last_call : UInt64? = nil,
              @longest_gap : UInt64 = 0_u64,
              @failed_at : UInt64? = nil,
            )
            end
          end

          # How long one cache lived, for the storage half of the report.
          class Life
            property tokens : UInt64
            property created : UInt64
            property expires_at : UInt64
            property ended : UInt64?
            property last_read : UInt64
            property line_gap : UInt64

            def initialize(
              @tokens : UInt64,
              @created : UInt64,
              @expires_at : UInt64,
              @ended : UInt64? = nil,
              @last_read : UInt64 = 0_u64,
              @line_gap : UInt64 = 0_u64,
            )
            end
          end

          getter policy : AutoCache
          getter display_prefix : String

          def initialize(@policy : AutoCache = AutoCache.default, @display_prefix : String = "rig-cache-")
            @clock = -> { Time.utc.to_unix.to_u64 }
            @leases = {} of String => Lease
            @lives = {} of String => Life
            @lineages = {} of String => Set(String)
            @lines = {} of String => Line
            @created = [] of CreatedCache
            @reads = {} of String => UInt64
            @retired = [] of String
            @lost = [] of String
            @events = [] of CacheEvent
            @calibration = nil.as(Float64?)
          end

          # The same book reading time from `clock` (Unix seconds).
          def with_clock(clock : Clock) : self
            @clock = clock
            self
          end

          # The same book naming its caches `<prefix><digest>`, so they can be
          # listed and swept.
          def with_display_prefix(prefix : String) : self
            @display_prefix = prefix
            self
          end

          # Everything that happened to the book's caches, in order.
          def events : Array(CacheEvent)
            @events.dup
          end

          # The caches the book holds, for a checkpoint, by name.
          def leases : Array(Lease)
            @leases.values.sort_by!(&.name)
          end

          # Put checkpointed leases back. Call `prove` next.
          def restore(leases : Array(Lease)) : Nil
            now = now()
            leases.each do |lease|
              @lives[lease.name] ||= Life.new(
                tokens: lease.tokens,
                created: now,
                expires_at: lease.expires_at,
                last_read: now,
              )
              @leases[lease.digest] = lease
            end
          end

          # What the caches did and cost so far.
          def report : CacheReport
            now = now()
            token_hours = @lives.values.sum do |life|
              ending = Math.min(life.ended || now, life.expires_at)
              life.tokens.to_f * saturating_sub(ending, life.created).to_f / 3600.0
            end
            CacheReport.new(
              created: @created.dup,
              reads: @reads.dup,
              retired: @retired.dup,
              lost: @lost.dup,
              token_hours: token_hours,
              live: leases,
            )
          end

          # A request's estimates: its prefix and each content's, calibrated by
          # what Gemini counted for the caches it has created so far.
          record Estimates,
            calibration : Float64,
            prefix : UInt64,
            contents : Array(UInt64)

          # What this request should read, create, retire and extend. `digests`
          # is `RequestBody.digests` over the same bytes, one boundary per
          # content.
          def plan(model : String, digests : Array(String), parsed : Parsed, roll_allowed : Bool) : Plan
            now = now()
            n = parsed.contents.size
            estimates = estimates_for(parsed)

            shared = track_lineage(digests, n)
            idle = idle_leases(now, model)
            read = longest_read(digests, n, model, now, idle)
            coverable = coverable(read, estimates, digests, n)
            line_key = line_key_for(read, digests, n)
            line, longest_gap = touch_line(line_key, now)
            ttl_secs = ttl_for(longest_gap)

            plan = Plan.new(read: read, retire: idle, line: line_key, coverable: coverable)

            # Past the ceiling, implicit caching serves: go inline until it
            # fails.
            if inline?(line, coverable)
              plan.read = nil
              return plan
            end

            failed_below = failed_below?(line, coverable)
            plan.create = prefix_create(digests, estimates, shared, failed_below, ttl_secs) ||
                          roll_create(digests, n, estimates, read, coverable, line, now, roll_allowed, failed_below, ttl_secs)
            plan.extend = extension(read, longest_gap, now, ttl_secs) if plan.create.nil?
            plan
          end

          private def estimates_for(parsed : Parsed) : Estimates
            Estimates.new(
              calibration: @calibration || 1.0,
              prefix: parsed.prefix.compact.sum(0_u64) { |raw| RequestBody.estimate(raw) },
              contents: parsed.contents.map { |raw| RequestBody.estimate(raw) },
            )
          end

          # Who shares this prefix: a second conversation on it (sub-agents,
          # concurrent users, or the conversation a compaction started).
          private def track_lineage(digests : Array(String), n : Int32) : Bool
            return false if n < 1

            lineage = (@lineages[digest_at(digests, 0)] ||= Set(String).new)
            lineage << digest_at(digests, 1)
            lineage.size >= 2
          end

          # A conversation cache unread for `MIN_IDLE_SECS`, or three times its
          # line's longest gap if longer, belongs to a conversation that moved
          # on.
          private def idle_leases(now : UInt64, model : String) : Array(Lease)
            @leases.values.select do |lease|
              next false unless lease.covers > 0 && lease.model == model

              life = @lives[lease.name]?
              next false unless life

              saturating_sub(now, life.last_read) > Math.max(MIN_IDLE_SECS, life.line_gap &* 3)
            end
          end

          # The longest live cache this request starts with; never the newest
          # content, and never one about to be retired.
          private def longest_read(digests : Array(String), n : Int32, model : String, now : UInt64, idle : Array(Lease)) : Lease?
            (Math.max(n, 1) - 1).downto(0) do |k|
              lease = @leases[digest_at(digests, k)]?
              next unless lease
              next unless lease.model == model
              next unless lease.expires_at > now + EXPIRY_MARGIN_SECS
              next if idle.any? { |gone| gone.name == lease.name }

              return lease
            end
            nil
          end

          # What a cache could hold here: the tokens it already holds plus the
          # contents after them, or the whole prefix when inline.
          private def coverable(read : Lease?, estimates : Estimates, digests : Array(String), n : Int32) : UInt64
            covered = read.try(&.covers) || 0
            tail_limit = Math.max(n - 1, covered)
            tail = tail_limit > covered ? estimates.contents[covered...tail_limit].sum(0_u64) : 0_u64
            scaled = (tail.to_f * estimates.calibration).to_u64
            lease = read
            return lease.tokens + scaled if lease

            ((estimates.prefix + tail).to_f * estimates.calibration).to_u64
          end

          # The conversation's line: its cache, or its first content when
          # inline.
          private def line_key_for(read : Lease?, digests : Array(String), n : Int32) : String
            lease = read
            return lease.digest if lease && lease.covers > 0

            digest_at(digests, Math.min(1, n))
          end

          # Touch the line and return it with its longest gap.
          private def touch_line(line_key : String, now : UInt64) : Tuple(Line, UInt64)
            line = (@lines[line_key] ||= Line.new(rolled_at: now))
            if last = line.last_call
              line.longest_gap = Math.max(line.longest_gap, saturating_sub(now, last))
            end
            line.last_call = now
            {line, line.longest_gap}
          end

          # A new cache's TTL follows the gaps between calls: at least the
          # policy's, at least twice the longest gap seen, never past the point
          # where storage costs more than a cached read saves.
          private def ttl_for(longest_gap : UInt64) : UInt64
            Math.max(Math.max(@policy.ttl_secs, Math.min(longest_gap &* 2, MAX_TTL_SECS)), 1_u64)
          end

          private def inline?(line : Line, coverable : UInt64) : Bool
            implicit = line.implicit
            serving = implicit.nil? || implicit >= 0.5
            coverable >= @policy.implicit_ceiling && serving
          end

          private def failed_below?(line : Line, coverable : UInt64) : Bool
            failed_at = line.failed_at
            !failed_at.nil? && coverable < failed_at + @policy.min_gain
          end

          # A prefix cache: worth making only once a second conversation shares
          # the prefix, since a cache read once never pays.
          private def prefix_create(
            digests : Array(String),
            estimates : Estimates,
            shared : Bool,
            failed_below : Bool,
            ttl_secs : UInt64,
          ) : Create?
            return if failed_below
            return unless shared
            return if @leases.has_key?(digest_at(digests, 0))
            return if (estimates.prefix.to_f * estimates.calibration).to_u64 < @policy.min_tokens

            Create.new(
              covers: 0,
              digest: digest_at(digests, 0),
              ttl_secs: ttl_secs,
              estimate: estimates.prefix,
              expected: (estimates.prefix.to_f * estimates.calibration).to_u64,
            )
          end

          # A conversation cache: it rolls once the premium the line has already
          # paid covers the new cache's creation and storage, and holds
          # everything but the newest content.
          private def roll_create(
            digests : Array(String),
            n : Int32,
            estimates : Estimates,
            read : Lease?,
            coverable : UInt64,
            line : Line,
            now : UInt64,
            roll_allowed : Bool,
            failed_below : Bool,
            ttl_secs : UInt64,
          ) : Create?
            return if failed_below
            return unless n >= 2 && roll_allowed

            cached = read.try(&.tokens) || 0_u64
            gain = saturating_sub(coverable, cached)
            held_hours = Math.max(saturating_sub(now, line.rolled_at), 60_u64).to_f / 3600.0
            cost = coverable.to_f * (1.0 + @policy.storage_ratio_per_hour * held_hours)
            return unless gain >= @policy.min_gain && coverable >= @policy.min_tokens && line.premium >= cost

            held = estimates.contents[0, n - 1].sum(0_u64)
            replacing = read
            Create.new(
              covers: n - 1,
              digest: digest_at(digests, n - 1),
              ttl_secs: ttl_secs,
              estimate: estimates.prefix + held,
              expected: coverable,
              replaces: replacing && replacing.covers > 0 ? replacing : nil,
            )
          end

          # A cache that would expire before its line's next call is extended
          # rather than replaced.
          private def extension(read : Lease?, longest_gap : UInt64, now : UInt64, ttl_secs : UInt64) : Extension?
            lease = read
            return unless lease
            return unless longest_gap > 0
            return unless saturating_sub(lease.expires_at, now) < (longest_gap &* 3) // 2

            Extension.new(lease: lease, ttl_secs: ttl_secs)
          end

          # Account for one reply's usage on `line`.
          def observe(line_key : String, read : String?, coverable : UInt64, cached : UInt64) : Nil
            p = @policy
            if name = read
              @reads[name] = (@reads[name]? || 0_u64) + 1
            end

            line = (@lines[line_key] ||= Line.new)
            missed = saturating_sub(coverable, cached).to_f
            if read.nil? && coverable >= p.implicit_floor
              ratio = cached.to_f / Math.max(coverable, 1_u64).to_f
              implicit = line.implicit.try { |ewma| 0.5 * ewma + 0.5 * ratio } || ratio
              line.implicit = implicit
              missed = 0.0 if implicit >= 0.5
            end
            line.premium += missed * (1.0 - p.cached_ratio)
          end

          # Record a cache Gemini created, returning the lease the transport
          # should honour.
          def created(
            from_line : String,
            create : Create,
            name : String,
            tokens : UInt64,
            model : String,
          ) : Lease
            now = now()
            lease = Lease.new(
              name: name,
              digest: create.digest,
              covers: create.covers,
              tokens: tokens,
              expires_at: now + create.ttl_secs,
              model: model,
            )

            if create.estimate > 0 && tokens > 0
              ratio = tokens.to_f / create.estimate.to_f
              @calibration = @calibration.try { |current| 0.5 * current + 0.5 * ratio } || ratio
            end

            previous = @lines[from_line]? || Line.new
            if create.covers > 0
              @lines[lease.digest] = Line.new(
                premium: 0.0,
                implicit: previous.implicit,
                rolled_at: now,
                last_call: previous.last_call,
                longest_gap: previous.longest_gap,
              )
            end
            @lives[name] = Life.new(
              tokens: tokens,
              created: now,
              expires_at: lease.expires_at,
              last_read: now,
              line_gap: previous.longest_gap,
            )
            @events << CacheEvent.created(
              name: name,
              tokens: tokens,
              estimated: create.expected,
              covers: create.covers,
              ttl_secs: create.ttl_secs,
              at: now,
            )
            @created << CreatedCache.new(name: name, tokens: tokens, at: now)
            @leases[lease.digest] = lease
            lease
          end

          # Record that Gemini refused a cache creation.
          def create_failed(line_key : String, coverable : UInt64, status : Int32?, message : String) : Nil
            now = now()
            if entry = @lines[line_key]?
              entry.failed_at = coverable
            end
            @events << CacheEvent.create_failed(status: status, message: message, at: now)
          end

          # Record that a cache's expiry was pushed back.
          def extended(lease : Lease, ttl_secs : UInt64) : Nil
            now = now()
            expires_at = now + ttl_secs
            if held = @leases[lease.digest]?
              held.expires_at = expires_at
              @leases[lease.digest] = held
            end
            if life = @lives[lease.name]?
              life.expires_at = expires_at
            end
            @events << CacheEvent.extended(name: lease.name, expires_at: expires_at, at: now)
          end

          # Record that a request read a cache.
          def touched(lease : Lease) : Nil
            now = now()
            gap = @lines[lease.digest]?.try(&.longest_gap) || 0_u64
            if life = @lives[lease.name]?
              life.last_read = now
              life.line_gap = Math.max(life.line_gap, gap)
            end
          end

          # The book deleted a cache it no longer needs.
          def retired(lease : Lease) : Nil
            now = now()
            @leases.delete(lease.digest)
            end_life(lease.name, now)
            @events << CacheEvent.retired(name: lease.name, at: now)
            @retired << lease.name
          end

          # A cache answered 403 when a request named it, and was forgotten.
          def lost(lease : Lease) : Nil
            now = now()
            @leases.delete(lease.digest)
            end_life(lease.name, now)
            @events << CacheEvent.lost(name: lease.name, at: now)
            @lost << lease.name
          end

          private def end_life(name : String, now : UInt64) : Nil
            if life = @lives[name]?
              life.ended ||= now
            end
          end

          private def now : UInt64
            @clock.call
          end

          private def digest_at(digests : Array(String), index : Int32) : String
            digests[index]? || ""
          end

          private def saturating_sub(a : UInt64, b : UInt64) : UInt64
            a > b ? a - b : 0_u64
          end
        end
      end
    end
  end
end
