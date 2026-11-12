require "http/client"
require "json"
require "log"
require "uri"
require "../../../http_client"
require "../../../provider_error"
require "../../../wire/encoded"
require "../../../wire/exchange"
require "../../../wire/mode"
require "../../../wire/opened"
require "../../../wire/transport"
require "../config"
require "../thought_replay"
require "./cache_book"
require "./parsed"
require "./plan"
require "./request_body"

module Crig
  module Providers
    module Gemini
      module Caching
        # The caching transport (upstream `client/gemini_caching.rs`'s
        # `Caching`): a generate-content transport that reads, creates, retires
        # and extends explicit caches as its `CacheBook` decides, then sends the
        # request on through the transport it wraps.
        #
        # For each `generateContent`/`streamGenerateContent` payload it parses
        # the body, digests it, asks the book what to do, applies the answer —
        # deleting retired caches, creating a cache the book decided on (under a
        # per-prefix lock, so two concurrent requests cannot both create it),
        # deleting the one a roll overgrows, extending one that would expire
        # before the line's next call — sends the stripped body that reads the
        # cache, and records the reply's usage on the book as its frames are
        # read. A cache that answers 403 was deleted elsewhere or expired early:
        # it is forgotten and the request is sent inline, once.
        #
        # A payload this transport does not understand passes through untouched
        # and byte for byte: a body that is not JSON, an endpoint that is not
        # generate-content, a multipart upload, or a request that already names a
        # cache of its own. Everything it sends still travels through the
        # wrapped transport, so honour that transport's own failures.
        #
        # The `cachedContents` requests are sent through the same transport, as
        # upstream does, so the book's resource I/O needs no second client. Every
        # failure a request it cannot build or read raises is the wrapped
        # transport's own `ProviderError`.
        #
        # Upstream wraps a `Model<GenerateContent, T>` through
        # `Model::caching(&book)`. The port has no Gemini generate-content wire
        # yet (the provider's completion surface is still a legacy client), so
        # there is no such model to wrap; take the transport directly and build
        # the model it should serve:
        #
        # ```
        # book = Crig::Providers::Gemini::Caching::CacheBook.new
        # transport = Crig::Providers::Gemini::Caching::Transport.new(
        #   Crig::Driver::HttpTransport.new(client),
        #   client.config,
        #   book,
        # )
        # ```
        #
        # `Model::caching(&book)` lands with that wire; it is registered in
        # `plans/v43.md` Phase 8.
        class Transport(T)
          include Crig::Wire::Transport

          # The credential and API root the `cachedContents` requests are built
          # from (upstream `wire.provider`).
          getter config : GeminiConfig
          # The book that decides what this transport reads and creates.
          getter book : CacheBook
          # Which thought signatures requests re-send. `CurrentTurn` lets a
          # conversation cache roll only when the newest content is the user's
          # text, since a roll drops the signatures the turns before it carried.
          getter thought_replay : ThoughtReplay

          def initialize(
            @inner : T,
            @config : GeminiConfig,
            @book : CacheBook,
            @thought_replay : ThoughtReplay = ThoughtReplay::All,
          )
            # One creation at a time per book: two requests that share a prefix
            # would otherwise each create a cache for it (upstream `book.create`).
            @create_lock = Mutex.new
          end

          # Plan, apply the plan, and send. Nothing is planned, created or sent
          # until the opening is read, as for the wrapped transport.
          def send(
            payload : Crig::Wire::Encoded,
            exchange : Crig::Wire::Exchange,
          ) : Crig::Wire::Opening(Crig::HttpClient::WireFrame)
            Crig::Wire::Opening(Crig::HttpClient::WireFrame).new(
              -> { open(payload, exchange) }
            )
          end

          private def open(
            payload : Crig::Wire::Encoded,
            exchange : Crig::Wire::Exchange,
          ) : Crig::Wire::Opened(Crig::HttpClient::WireFrame)
            mode = exchange.mode
            request = cacheable(payload)
            # Not a request this transport caches: hand it on unchanged.
            return @inner.send(payload, exchange).open unless request

            digests = RequestBody.digests(request.model, request.parsed)
            plan = @book.plan(
              request.model,
              digests,
              request.parsed,
              roll_allowed?(request.parsed),
            )
            plan.retire.each { |idle| delete(idle) }
            read, line = apply_plan(request, plan)

            sent, read = replay(payload, request, read)
            if lease = read
              return cached_reply(payload, sent, mode, request.bytes, lease, line, plan.coverable)
            end

            observed(@inner.send(sent, Crig::Wire::Exchange.new(mode)).open, line, nil, plan.coverable)
          end

          # The request taken apart for caching, or nil when it is not one this
          # transport caches: a body that is not JSON, a multipart upload, an
          # endpoint that is not generate-content, or a request that already
          # names a cache of its own.
          private def cacheable(payload : Crig::Wire::Encoded) : Cacheable?
            bytes = payload.body.bytes
            return unless bytes

            parsed = RequestBody.parse(bytes)
            return unless parsed
            return if parsed.has_cached_content?

            model = model_of(URI.parse(payload.request.resource).path.presence || "/")
            return unless model

            Cacheable.new(model, parsed, bytes)
          end

          # Apply the plan: retire, create, delete what a roll overgrows, extend
          # one about to expire. Returns the cache the request reads and the line
          # it belongs to.
          private def apply_plan(request : Cacheable, plan : Plan) : Tuple(Lease?, String)
            read = plan.read
            line = plan.line
            if decision = plan.create
              if lease = create(request.model, request.parsed, decision, plan.line, plan.coverable)
                if replaced = decision.replaces
                  delete(replaced) unless replaced.name == lease.name
                end
                # A rolled cache re-keys the conversation's line.
                line = lease.digest if lease.covers > 0
                read = lease
              end
            end
            if extension = plan.extend
              extend_ttl(extension.lease, extension.ttl_secs) if read.try(&.name) == extension.lease.name
            end
            {read, line}
          end

          # The payload to send and the cache it reads: the stripped body when a
          # lease covers part of the request, the request's own bytes otherwise.
          # A lease that covers more than the request has is not read at all.
          private def replay(
            payload : Crig::Wire::Encoded,
            request : Cacheable,
            read : Lease?,
          ) : Tuple(Crig::Wire::Encoded, Lease?)
            lease = read
            return {payload.with_bytes(request.bytes), nil} unless lease

            if stripped = RequestBody.stripped(request.parsed, lease)
              return {payload.with_bytes(stripped), lease}
            end
            # The lease covers more than this request has: send it whole, and
            # count no read for it.
            {payload.with_bytes(request.bytes), nil}
          end

          # Send a request that names a cache, re-sending it inline exactly once
          # when the cache answers 403: it was deleted elsewhere or expired
          # early (upstream's first-frame check, which the port reads as the
          # opening's failure or its first frame's, since a rejected reply is
          # raised here rather than delivered in-band).
          private def cached_reply(
            payload : Crig::Wire::Encoded,
            sent : Crig::Wire::Encoded,
            mode : Crig::Wire::Mode,
            bytes : Bytes,
            lease : Lease,
            line : String,
            coverable : UInt64,
          ) : Crig::Wire::Opened(Crig::HttpClient::WireFrame)
            if first = open_with_first_frame(sent, mode)
              opened, pending, rest = first
              @book.touched(lease)
              return observed(opened, line, lease.name, coverable, pending, rest)
            end

            @book.lost(lease)
            reopened = @inner.send(payload.with_bytes(bytes), Crig::Wire::Exchange.new(mode)).open
            observed(reopened, line, nil, coverable)
          end

          # The reply and the first frame read off it, which a 403 check needs
          # but must not drop. nil when the cache answered 403; any other
          # failure is raised as the wrapped transport raised it.
          private def open_with_first_frame(
            sent : Crig::Wire::Encoded,
            mode : Crig::Wire::Mode,
          ) : Tuple(
            Crig::Wire::Opened(Crig::HttpClient::WireFrame),
            Array(Crig::HttpClient::WireFrame),
            Iterator(Crig::HttpClient::WireFrame),
          )?
            opened = @inner.send(sent, Crig::Wire::Exchange.new(mode)).open
            rest = opened.frames.each
            first = rest.next
            pending =
              if first.is_a?(Iterator::Stop)
                [] of Crig::HttpClient::WireFrame
              else
                [first.as(Crig::HttpClient::WireFrame)]
              end
            {opened, pending, rest}
          rescue error : Crig::ProviderError
            raise error unless error.provider_response_status == 403

            nil
          end

          # The reply, recording each frame's final usage on the book as the
          # decoder reads it. Frames already read off `opened` ride as
          # `pending`/`rest`, so the first one is not lost.
          private def observed(
            opened : Crig::Wire::Opened(Crig::HttpClient::WireFrame),
            line : String,
            read_name : String?,
            coverable : UInt64,
            pending : Array(Crig::HttpClient::WireFrame) = [] of Crig::HttpClient::WireFrame,
            rest : Iterator(Crig::HttpClient::WireFrame)? = nil,
          ) : Crig::Wire::Opened(Crig::HttpClient::WireFrame)
            observer = ->(frame : Crig::HttpClient::WireFrame) do
              if cached = final_cached(frame)
                @book.observe(line, read_name, coverable, cached)
              end
              nil
            end
            Crig::Wire::Opened(Crig::HttpClient::WireFrame).new(
              Observed.new(pending, rest || opened.frames.each, observer),
              request_id: opened.request_id,
              status: opened.status,
              headers: opened.headers,
              route: opened.route,
              document: opened.document,
            )
          end

          # Whether a conversation cache may roll: `All` replays every signature,
          # so any request may roll; `CurrentTurn` keeps only the current turn's,
          # so a roll is allowed only when the newest content is the user's own
          # text (upstream `roll_allowed`).
          private def roll_allowed?(parsed : Parsed) : Bool
            case @thought_replay
            in .all?          then true
            in .current_turn? then parsed.contents.last?.try { |raw| RequestBody.user_text?(raw) } == true
            end
          end

          # `payload`'s model when it addresses a generate-content endpoint,
          # else nil. `/models/<model>:<verb>` is the shape both modes use.
          private def model_of(path : String) : String?
            rest = path.split("/models/")[1]?
            return unless rest

            model, verb = rest.split(':', 2)
            return unless verb

            verb = verb.split('?').first
            return unless verb == "generateContent" || verb == "streamGenerateContent"

            model
          end

          # The final `cachedContentTokenCount` a frame reports, when the frame
          # ends the reply: a candidate states a finish reason and the usage
          # states a cached count. Any other frame reports nothing.
          private def final_cached(frame : Crig::HttpClient::WireFrame) : UInt64?
            reply =
              begin
                FinalReply.from_json(frame.as_str)
              rescue JSON::ParseException | JSON::SerializableError
                return
              end
            finished = reply.candidates.any? { |candidate| !candidate.finish_reason.nil? }
            return unless finished

            reply.usage_metadata.try(&.cached_content_token_count)
          end

          # A request this transport caches, taken apart: its model, its parsed
          # body and the exact bytes it was built from.
          private record Cacheable,
            model : String,
            parsed : Parsed,
            bytes : Bytes

          # What one `cachedContents` request answered: its status when the reply
          # carried one, its body, and the failure it raised when it raised one.
          private record Reply,
            status : Int32?,
            body : String,
            error : String?

          # Send one `cachedContents` request through the wrapped transport and
          # read its whole reply (upstream `Caching::resource`).
          private def resource(method : String, path : String, body : Bytes?) : Reply
            request = HTTP::Request.new(method, @config.uri(path))
            request.headers["Content-Type"] = "application/json"
            payload = Crig::Wire::Encoded.new(
              request,
              Crig::HttpClient::Framing::Whole,
              body: Crig::Wire::Body.new(body || Bytes.empty),
            )
            opened =
              begin
                @inner.send(payload, Crig::Wire::Exchange.new(Crig::Wire::Mode::Unary)).open
              rescue error : Crig::ProviderError
                return Reply.new(error.provider_response_status, "", error.message)
              end

            body_text = String::Builder.new
            begin
              opened.frames.each { |frame| body_text << frame.as_str }
            rescue error : Crig::ProviderError
              return Reply.new(
                error.provider_response_status,
                error.provider_response_body || "",
                error.message,
              )
            end
            Reply.new(nil, body_text.to_s, nil)
          end

          # Delete a cache and retire it. A cache already gone (403/404) counts
          # as deleted; any other failure is only worth a warning, since the book
          # has already stopped reading it.
          private def delete(lease : Lease) : Nil
            reply = resource("DELETE", "/v1beta/#{lease.name}", nil)
            status = reply.status
            if reply.error && status != 403 && status != 404
              Log.warn { "gemini cache delete failed for #{lease.name} (status #{status || 0})" }
            end
            @book.retired(lease)
          end

          # Push a cache's expiry back, recording it only when the provider
          # accepted the update (upstream `Caching::extend`; `extend` is a
          # Crystal keyword, so the port spells it out).
          private def extend_ttl(lease : Lease, ttl_secs : UInt64) : Nil
            body = %({"ttl":"#{ttl_secs}s"}).to_slice
            reply = resource("PATCH", "/v1beta/#{lease.name}?updateMask=ttl", body)
            @book.extended(lease, ttl_secs) if reply.error.nil?
          end

          # Create the cache `decision` describes, unless one already exists for
          # its digest. Returns the lease to read, or nil when the provider
          # refused the creation (recorded on the book, so the line is not
          # retried until it grows) or answered a reply this build cannot read.
          private def create(
            model : String,
            parsed : Parsed,
            decision : Create,
            line : String,
            coverable : UInt64,
          ) : Lease?
            @create_lock.synchronize do
              if existing = @book.leases.find { |held| held.digest == decision.digest }
                next existing
              end

              display_name = "#{@book.display_prefix}#{RequestBody.short_digest(decision.digest)}"
              body = RequestBody.cache_body(
                model,
                parsed,
                decision.covers,
                display_name,
                decision.ttl_secs,
              )
              next unless body

              reply = resource("POST", "/v1beta/cachedContents", body)
              if reply.error
                message = envelope_message(reply.body) || reply.error || ""
                @book.create_failed(line, coverable, reply.status, message)
                next
              end

              created_body = created_resource(reply.body)
              next unless created_body

              @book.created(line, decision, created_body[:name], created_body[:tokens], model)
            end
          end

          # The `message` a failed creation's reply carries, when it carries one
          # (upstream's `Envelope`).
          private def envelope_message(body : String) : String?
            FailedEnvelope.from_json(body).error.message
          rescue JSON::ParseException | JSON::SerializableError
            nil
          end

          # The `name` and `totalTokenCount` a successful creation's reply
          # carries. A reply of any other shape names no cache, so nothing is
          # recorded and the request goes inline (upstream's `known(..)?`).
          private def created_resource(body : String) : NamedTuple(name: String, tokens: UInt64)?
            resource = CreatedResource.from_json(body)
            tokens = resource.usage_metadata.try(&.total_token_count) || 0_u64
            {name: resource.name, tokens: tokens}
          rescue JSON::ParseException | JSON::SerializableError
            nil
          end

          # A `cachedContents` reply that names the cache it created.
          struct CreatedResource
            include JSON::Serializable

            getter name : String
            @[JSON::Field(key: "usageMetadata")]
            getter usage_metadata : CreatedUsage?
          end

          # How much the creation was billed for.
          struct CreatedUsage
            include JSON::Serializable

            @[JSON::Field(key: "totalTokenCount")]
            getter total_token_count : UInt64 = 0_u64
          end

          # A failed creation's body.
          struct FailedEnvelope
            include JSON::Serializable

            getter error : FailedBody
          end

          struct FailedBody
            include JSON::Serializable

            getter message : String
          end

          # The slice of a generate-content reply the usage observation reads.
          struct FinalReply
            include JSON::Serializable

            @[JSON::Field(key: "usageMetadata")]
            getter usage_metadata : FinalUsage?
            getter candidates : Array(FinalCandidate)
          end

          struct FinalUsage
            include JSON::Serializable

            @[JSON::Field(key: "cachedContentTokenCount")]
            getter cached_content_token_count : UInt64 = 0_u64
          end

          struct FinalCandidate
            include JSON::Serializable

            @[JSON::Field(key: "finishReason")]
            getter finish_reason : String?
          end

          # A reply's frames, reporting each one to the book before the decoder
          # sees it (upstream's `map_frames` + `inspect`).
          private class Observed
            include Iterator(Crig::HttpClient::WireFrame)

            def initialize(
              @pending : Array(Crig::HttpClient::WireFrame),
              @rest : Iterator(Crig::HttpClient::WireFrame),
              @observer : Proc(Crig::HttpClient::WireFrame, Nil),
            )
            end

            def next : Crig::HttpClient::WireFrame | Iterator::Stop
              frame = @pending.shift? || @rest.next
              return stop if frame.is_a?(Iterator::Stop)

              @observer.call(frame)
              frame
            end
          end
        end
      end
    end
  end
end
