require "./adapter_analysis"
require "./adapter_event"
require "./adapter_verdict"
require "./action"
require "./emitter"
require "./observation"
require "./stage"
require "./subject"
require "./witness"

module Crig
  module Observe
    # The send-ordinal counter an operation's contexts share (upstream's
    # `Arc<Mutex<Option<u64>>>`): nil once identity is exhausted, so an ordinal
    # is never reused and the counter never wraps.
    class AdapterOrdinals
      property next : UInt64?

      def initialize(@next : UInt64? = 1_u64)
      end

      # The next ordinal, or nil when identity is exhausted. The last allocatable
      # ordinal is `UInt64::MAX`, after which the counter stays exhausted.
      def take : UInt64?
        number = @next
        return unless number

        @next = number == UInt64::MAX ? nil : number + 1
        number
      end
    end

    # A caller-supplied witness and logical operation identity (upstream
    # `observe::adapter::AdapterContext`, #2502).
    #
    # Clone it for retries of the same operation: the witness, the operation and
    # the send counter are shared, while the subject and any host ordinal belong
    # to the clone. `#for_host_attempt` is how a host binds its own dispatch
    # attempt without relabeling a concurrent in-flight fact.
    class AdapterContext
      # The emitter every adapter fact names.
      EMITTER_NAME = "rig-core/adapter"

      getter operation : String
      # The counter this operation's contexts share.
      getter ordinals : AdapterOrdinals
      # How many attempts this context has begun, and the last ordinal it handed
      # out. A close with no attempt is silent, as upstream's empty slot is.
      property begun : Int32 = 0
      property last_ordinal : UInt64? = nil
      # Whether the attempt has already been closed: a reply is closed once,
      # whichever path reaches its end.
      property? closed : Bool
      @witness : Witness
      @subject : Subject
      @host_attempt : UInt64?

      def initialize(
        @witness : Witness,
        @subject : Subject,
        @operation : String,
        @ordinals : AdapterOrdinals = AdapterOrdinals.new,
        @host_attempt : UInt64? = nil,
      )
        @closed = false
      end

      # Bind this context to a host dispatch attempt: the witness, the operation
      # and the send counter stay shared; the subject and host ordinal are the
      # caller's.
      def for_host_attempt(subject : Subject, attempt : UInt64) : self
        AdapterContext.new(@witness, subject, @operation, @ordinals, attempt)
      end

      # Start the counter at the last allocatable ordinal, so the next send is
      # the final one and the one after it is refused. (Upstream's specs reach
      # into the same counter; this states it, and it applies to clones too.)
      def with_last_ordinal : self
        @ordinals.next = UInt64::MAX
        self
      end

      # Begin a send: allocate the next ordinal and record its start under a
      # credential-free route template. Nil when identity is exhausted — nothing
      # is sent, and no id is reused.
      def begin(method : String, route : String) : AdapterAttempt?
        number = @ordinals.take
        return unless number

        @begun += 1
        @last_ordinal = number
        emit(number, AdapterEvent.started(method, route))
        # The ordinal just taken was the last one this context can assign.
        emit(nil, AdapterEvent.identity_exhausted) if @ordinals.next.nil?
        AdapterAttempt.new(self, number)
      end

      # Close the attempt this call began, if any: a context whose transport did
      # not observe the send stays silent, as upstream's uninstalled slot does.
      # The driver owns the reply's lifecycle here, so it closes what the
      # transport opened (upstream shares one slot between the two).
      def finish(ending : AdapterEnding) : Nil
        return if @begun.zero? || closed?

        @closed = true
        emit(@last_ordinal, AdapterEvent.finished(ending))
      end

      # One fact of an attempt, or a fact that names no ordinal (identity
      # exhausted).
      protected def emit(attempt : UInt64?, event : AdapterEvent, analysis : AdapterAnalysis? = nil) : Nil
        @witness.observe(
          Observation.new(
            @subject,
            Stage::Handler,
            Emitter.named(EMITTER_NAME),
            Action.adapter(
              AdapterObservation.new(
                @operation,
                event,
                attempt: attempt,
                host_attempt: @host_attempt,
                analysis: analysis,
              ),
            ),
          ),
        )
      end
    end

    # One send, owned by the caller until it closes (upstream
    # `observe::adapter::AdapterAttempt`, #2502): it records the boundary's facts
    # and closes exactly once, recording a drop if the caller never did.
    class AdapterAttempt
      getter number : UInt64

      @closed : Bool
      @response_seen : Bool
      @pending_response_id : String?

      def initialize(@context : AdapterContext, @number : UInt64)
        @closed = false
        @response_seen = false
        @pending_response_id = nil
      end

      # Record one boundary fact.
      def emit(event : AdapterEvent) : Nil
        @context.emit(@number, event)
      end

      # Record the provider's verdict, and the response id it named. An id-only
      # payload manufactures no semantic event: the id is retained (at most one)
      # until the next verdict or the attempt's close.
      def provider(verdict : AdapterVerdict, response_id : String? = nil) : Nil
        @pending_response_id = response_id if response_id
        return if verdict.default?

        pending = @pending_response_id
        @pending_response_id = nil
        @context.emit(@number, AdapterEvent.provider(verdict), AdapterAnalysis.new(response_id: pending))
      end

      # Record the response's status, once per attempt: a repeated status is the
      # same fact, and the allowlisted headers ride along as analysis.
      def response(status : Int32, headers : Hash(String, String)? = nil) : Nil
        return if @response_seen

        @response_seen = true
        analysis = headers ? AdapterAnalysis.new(headers: headers) : nil
        @context.emit(@number, AdapterEvent.response(status), analysis)
      end

      # Close the attempt. A closed attempt is not closed twice.
      def finish(ending : AdapterEnding) : Nil
        return if @closed

        @closed = true
        pending = @pending_response_id
        @pending_response_id = nil
        @context.emit(@number, AdapterEvent.finished(ending), AdapterAnalysis.new(response_id: pending))
      end

      # The caller dropped the attempt without closing it: record that. Upstream
      # does this in `Drop`; Crystal's GC finalizer is the same best-effort hook,
      # so `#abandon` is the explicit path a driver and a spec take.
      def abandon : Nil
        finish(AdapterEnding.dropped)
      end

      def closed? : Bool
        @closed
      end

      def finalize
        abandon
      end
    end
  end
end
