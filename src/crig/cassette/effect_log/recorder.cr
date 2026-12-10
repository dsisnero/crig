require "json"
require "../../completion/native/origin"
require "../../effect/effect_kind"
require "../../effect/effect_record"
require "../../error_report"
require "../../serve/recorder"
require "../../streaming/event"
require "../../tool/result_context"
require "./header"
require "./log"
require "./recorded_stream_error"

module Crig
  module Cassette
    module EffectLog
      # The effect-log recorder (upstream `EffectLogRecorder`): a
      # `Crig::Serve::Recorder` that folds every served dispatch into a [Log],
      # in dispatch order regardless of the order the answers resolved in.
      #
      # A streamed dispatch keeps its folded completion, and — when asked to keep
      # them — its events verbatim, so a replay re-emits the original delta
      # boundaries.
      #
      # This is the implementation the port's packaging decision withheld: the
      # interface ships in `serve`, and the log a host records is this one.
      class Recorder < Crig::Serve::Recorder
        # One dispatch the recorder has seen: opened at serve time, filled at
        # resolution. The slot is found from the back, so the newest slot of an
        # id is the one an event or an outcome lands on.
        private class Slot
          property kind : Crig::Effect::EffectKind
          property tool_output : Crig::Tool::ToolResultContext?
          property outcome : (Crig::Effect::Outcome | Crig::ErrorReport)?
          property transcript : Crig::Streaming::Transcript?
          property stream_origin : Crig::Completion::Origin?

          getter id : Crig::Effect::EffectId
          getter key : Crig::Effect::HandlerKey
          getter origin : Crig::Serve::Origin

          def initialize(
            @id : Crig::Effect::EffectId,
            @key : Crig::Effect::HandlerKey,
            @kind : Crig::Effect::EffectKind,
            @origin : Crig::Serve::Origin,
            keep : Bool,
          )
            @tool_output = nil
            @outcome = nil
            @transcript = keep && @kind.streams? ? Crig::Streaming::Transcript.new : nil
            @stream_origin = nil
          end

          # The record this slot closes, or nil while it is in flight.
          def record : Crig::Effect::EffectRecord?
            answer = @outcome
            return if answer.nil?

            Crig::Effect::EffectRecord.new(
              tool_output: @tool_output,
              id: @id,
              key: @key,
              kind: @kind,
              outcome: answer,
              events: @transcript,
              stream_origin: @stream_origin,
              parent: @origin.parent,
              scope: @origin.scope,
            )
          end
        end

        @slots : Array(Slot)
        @header : Header
        # Records per key, taken or not: the signature names a key while one
        # exists, and forgets it when a layer's decision discards the last.
        @touched : Hash(Crig::Effect::HandlerKey, Int32)
        @keep_events : Bool
        @slots_mutex : Mutex
        @header_mutex : Mutex
        @touched_mutex : Mutex

        # An empty recorder: a stream is recorded as its folded completion.
        def initialize(@keep_events : Bool = false)
          @slots = [] of Slot
          @header = Header.default
          @touched = {} of Crig::Effect::HandlerKey => Int32
          @slots_mutex = Mutex.new(:reentrant)
          @header_mutex = Mutex.new(:reentrant)
          @touched_mutex = Mutex.new(:reentrant)
        end

        # A recorder that keeps a streamed dispatch's events verbatim in its
        # record, so a replay re-emits the original delta boundaries. It costs
        # the events' size per streamed dispatch; the fold is the default.
        def self.keeping_stream_events : self
          new(true)
        end

        # A snapshot of registered handlers, program identity, and the effect
        # signature accumulated from served dispatches.
        def header : Header
          @header_mutex.synchronize { @header.copy }
        end

        # Stamp one program's identity under its scope (`Header#programs`): a
        # shared log names each program by its scope.
        def set_program_identity(scope : String, identity : ProgramIdentity) : Nil
          @header_mutex.synchronize { @header.programs[scope] = identity }
        end

        # A copy of every resolved dispatch so far, in dispatch order, under the
        # header. A dispatch still in flight is not in the log yet; it takes its
        # place (ahead of everything served after it) when it resolves.
        def log : Log
          records = @slots_mutex.synchronize do
            @slots.compact_map(&.record)
          end
          log = Log.new(header, records)
          log.retain_recorded_deliveries
          log
        end

        # Take the resolved dispatches, leaving the recorder holding only the ones
        # still in flight; the header stays (the signature keeps growing).
        def take : Log
          taken = [] of Crig::Effect::EffectRecord
          @slots_mutex.synchronize do
            remaining = [] of Slot
            @slots.each do |slot|
              record = slot.record
              if record.nil?
                remaining << slot
              else
                taken << record
              end
            end
            @slots = remaining
          end
          taken_ids = taken.map(&.id)

          @header_mutex.synchronize do
            taken_header = @header.copy
            @header.stream_errors.select! { |id, _| !taken_ids.includes?(id) }
            if deliveries = @header.deliveries
              deliveries.reject! { |delivery| taken_ids.includes?(delivery.id) }
            end
            log = Log.new(taken_header, taken)
            log.retain_recorded_deliveries
            log
          end
        end

        # Dispatches recorded and not yet resolved.
        def in_flight : Int32
          @slots_mutex.synchronize { @slots.count { |slot| slot.outcome.nil? } }
        end

        # -- The recorder interface ------------------------------------------

        def handlers(handlers : Array(Crig::Effect::HandlerDescriptor)) : Nil
          @header_mutex.synchronize do
            handlers.each do |handler|
              index = @header.handlers.index { |known| known.key == handler.key }
              if index
                @header.handlers[index] = handler
              else
                @header.handlers << handler
              end
            end
          end
        end

        def begin(
          id : Crig::Effect::EffectId,
          key : Crig::Effect::HandlerKey,
          kind : Crig::Effect::EffectKind,
          origin : Crig::Serve::Origin,
        ) : Nil
          @header_mutex.synchronize { @header.signature.insert_if_absent(key, kind.family) }
          @touched_mutex.synchronize do
            @touched[key] = (@touched[key]? || 0) + 1
          end
          @slots_mutex.synchronize do
            @slots << Slot.new(id, key, kind, origin, @keep_events)
          end
        end

        # A layer decided the dispatch before any handler served it: no record.
        def discard(id : Crig::Effect::EffectId) : Nil
          key : Crig::Effect::HandlerKey? = nil
          @slots_mutex.synchronize do
            position = @slots.rindex { |slot| slot.id == id }
            key = @slots.delete_at(position).key if position
          end
          @header_mutex.synchronize do
            @header.stream_errors.delete(id)
            if deliveries = @header.deliveries
              deliveries.reject! { |delivery| delivery.id == id }
            end
          end
          discarded = key
          return if discarded.nil?

          @touched_mutex.synchronize do
            remaining = (@touched[discarded]? || 0) - 1
            if remaining <= 0
              @touched.delete(discarded)
              @header_mutex.synchronize { @header.signature.remove(discarded) }
            else
              @touched[discarded] = remaining
            end
          end
        end

        # A layer served `kind` in place of what began: the record's request is
        # what the innermost handler served.
        def patch(id : Crig::Effect::EffectId, kind : Crig::Effect::EffectKind) : Nil
          @slots_mutex.synchronize do
            position = @slots.rindex { |slot| slot.id == id }
            @slots[position].kind = kind if position
          end
        end

        def keep_events? : Bool
          @keep_events
        end

        # One streamed item of `id`, in the order the stream yielded it.
        def event(
          id : Crig::Effect::EffectId,
          item : Crig::Streaming::Item(Crig::Streaming::StreamEvent),
        ) : Nil
          @slots_mutex.synchronize do
            position = @slots.rindex { |slot| slot.id == id }
            return if position.nil?

            @slots[position].transcript.try(&.push(item))
          end
        end

        # Who the streamed reply of `id` is from, before its first item, when the
        # items are kept.
        def origin(id : Crig::Effect::EffectId, origin : Crig::Completion::Origin) : Nil
          @slots_mutex.synchronize do
            position = @slots.rindex { |slot| slot.id == id }
            return if position.nil?

            slot = @slots[position]
            slot.stream_origin = origin unless slot.transcript.nil?
          end
        end

        # An error item at its original position in a kept stream.
        def stream_error(id : Crig::Effect::EffectId, error : Crig::ErrorReport) : Nil
          transcript = @slots_mutex.synchronize do
            position = @slots.rindex { |slot| slot.id == id }
            position ? @slots[position].transcript : nil
          end
          return if transcript.nil?

          @header_mutex.synchronize do
            errors = @header.stream_errors[id] ||= [] of RecordedStreamError
            errors << RecordedStreamError.new(transcript.as(Crig::Streaming::Transcript).size + errors.size, error)
          end
        end

        # Explicitly published tool output, delivered before `resolve`.
        def tool_output(id : Crig::Effect::EffectId, output : Crig::Tool::ToolResultContext) : Nil
          @slots_mutex.synchronize do
            position = @slots.rindex { |slot| slot.id == id && slot.outcome.nil? }
            @slots[position].tool_output = output if position
          end
        end

        def resolve(
          id : Crig::Effect::EffectId,
          outcome : Crig::Effect::Outcome | Crig::ErrorReport,
        ) : Nil
          @slots_mutex.synchronize do
            position = @slots.rindex { |slot| slot.id == id }
            @slots[position].outcome = outcome if position
          end
        end

        def unsupported_delivery(reason : String) : Nil
          @header_mutex.synchronize do
            @header.delivery_limitations << reason unless @header.delivery_limitations.includes?(reason)
          end
        end

        def begin_delivery_tracking : Nil
          @header_mutex.synchronize do
            @header.deliveries ||= [] of Crig::Effect::Delivery
          end
        end

        def delivery(delivery : Crig::Effect::Delivery) : Nil
          @slots_mutex.synchronize do
            return unless @slots.any? { |slot| slot.id == delivery.id }
          end
          @header_mutex.synchronize do
            (@header.deliveries ||= [] of Crig::Effect::Delivery) << delivery
          end
        end
      end
    end
  end
end
