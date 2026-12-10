require "../../effect/effect_record"
require "../../error_report"
require "../../provider_error"
require "../../serve/reply"
require "../../streaming/relayed"

module Crig
  module Cassette
    module EffectLog
      # A recorded stream replayed as its relay (upstream's `Reply::Stream` in
      # `EffectLogReplayer::serve`): who the reply was from, the kept items in
      # their original order, the errors at the positions they were recorded at,
      # and the response the record folded — or the recorded failure when no kept
      # item reproduced it.
      #
      # Upstream's items are `Result<Relayed, ErrorReport>`; the port's relays
      # raise a failure when the item is pulled (`Streaming::RelayedIterator`), so
      # an error position raises the report instead of yielding it, and the stream
      # ends there.
      class ReplayedStream
        include Iterator(Crig::Streaming::Relayed)

        def initialize(record : Crig::Effect::EffectRecord, errors : Array(RecordedStreamError))
          @steps = [] of Crig::Streaming::Relayed | Crig::ErrorReport
          @position = 0
          @finished = false
          build(record, errors)
        end

        def next : Crig::Streaming::Relayed | Iterator::Stop
          return Iterator::Stop::INSTANCE if @finished

          step = @steps[@position]?
          if step.nil?
            @finished = true
            return Iterator::Stop::INSTANCE
          end

          @position += 1
          case step
          when Crig::Streaming::Relayed
            step
          else
            @finished = true
            raise Crig::ProviderError.relayed(step)
          end
        end

        private def build(record : Crig::Effect::EffectRecord, errors : Array(RecordedStreamError)) : Nil
          if origin = record.stream_origin
            @steps << Crig::Streaming::Relayed.origin(origin)
          end

          done, ending = answer_parts(record, errors)
          items = record.events.try(&.into_items) || [] of Crig::Streaming::Item(Crig::Streaming::StreamEvent)
          events = items.size
          index = 0
          (0...(events + errors.size)).each do |position|
            recorded_error = errors.find { |error| error.item == position }
            if recorded_error.nil?
              item = items[index]?
              index += 1
              @steps << Crig::Streaming::Relayed.item(item) unless item.nil?
            else
              if position >= events && !done.nil?
                @steps << Crig::Streaming::Relayed.done(done)
                done = nil
              end
              @steps << recorded_error.error
            end
          end
          @steps << Crig::Streaming::Relayed.done(done) unless done.nil?
          @steps << ending unless ending.nil?
        end

        # The response this stream ends with, and the recorded failure it ends
        # with instead when no kept item carried it. A reply that ended well ended
        # before any error it went on to carry: an earlier error would have been
        # its outcome. A recorded failure with no separate error item is the
        # stream's ending, unless it is the truncated report (a reply the provider
        # cut short simply ends).
        private def answer_parts(
          record : Crig::Effect::EffectRecord,
          errors : Array(RecordedStreamError),
        ) : Tuple(Crig::Completion::CompletionResponse(JSON::Any)?, Crig::ErrorReport?)
          answer = record.outcome
          case answer
          when Crig::Effect::Outcome
            {answer.completion, nil}
          when Crig::ErrorReport
            {nil, errors.empty? && !truncated?(answer) ? answer : nil}
          else
            {nil, nil}
          end
        end

        # Whether `report` is the truncated reply the port states for a stream
        # that stopped early (`Serve.stream_truncated`).
        private def truncated?(report : Crig::ErrorReport) : Bool
          truncated = Crig::Serve.stream_truncated
          report.kind == truncated.kind && report.message == truncated.message
        end
      end
    end
  end
end
