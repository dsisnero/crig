require "json"
require "../../error_kind"
require "../../error_report"
require "../../effect/effect_record"
require "./checkpoint"
require "./header"

module Crig
  module Cassette
    module EffectLog
      # A recorded run: metadata and the exchanges in dispatch order (upstream
      # `EffectLog`).
      #
      # A class rather than upstream's struct, because `tail` and
      # `retain_recorded_deliveries` are steps of one value the recorder and a
      # resuming driver keep narrowed.
      class Log
        # What the log says about the run.
        getter header : Header
        # The exchanges, in dispatch order.
        getter records : Array(Crig::Effect::EffectRecord)

        def initialize(@header : Header = Header.default, @records : Array(Crig::Effect::EffectRecord) = [] of Crig::Effect::EffectRecord)
        end

        # A log over `records` with a default header whose signature is read off
        # them.
        def self.from_records(records : Array(Crig::Effect::EffectRecord)) : self
          header = Header.default
          records.each do |record|
            header.signature.insert_if_absent(record.key, record.kind.family)
          end
          new(header, records)
        end

        # The records from `at` onward, with the metadata restricted to them
        # (upstream `EffectLog::tail`). A position at or beyond the end yields an
        # empty tail.
        def tail(at : Int32) : self
          tail = Log.new(@header.copy, (@records[at..]? || [] of Crig::Effect::EffectRecord).dup)
          tail.retain_recorded_deliveries
          tail
        end

        # Drop delivery entries outside this log's records, preserving order and
        # batch identities. Upstream keeps this crate-private; Crystal has no
        # crate visibility, so it is public and documented as the recorder's and
        # a tail's own step.
        def retain_recorded_deliveries : Nil
          ids = @records.map(&.id)
          @header.stream_errors.select! { |id, _| ids.includes?(id) }
          if deliveries = @header.deliveries
            deliveries.select! { |delivery| ids.includes?(delivery.id) }
          end
        end

        # A checkpoint holding `state`, the position `at`, and the next record
        # id, together with the remaining log (upstream `EffectLog::checkpoint`).
        def checkpoint(at : Int32, state : S) : Tuple(Checkpoint(S), Log) forall S
          following = @records[at]?.try(&.id)
          {Checkpoint(S).new(at, state, CHECKPOINT_FORMAT, following), tail(at)}
        end

        # `tail`, validated against `checkpoint`, or the refusal that says why it
        # does not follow (upstream `EffectLog::from_checkpoint`). An ending
        # checkpoint requires an empty tail.
        def self.from_checkpoint(checkpoint : Checkpoint(S), tail : Log) : Log forall S
          unless checkpoint.format == CHECKPOINT_FORMAT
            raise refuse(
              "resume refused: the checkpoint is format #{checkpoint.format}, this rig reads format #{CHECKPOINT_FORMAT}",
            )
          end
          first = tail.records.first?.try(&.id)
          return tail if first == checkpoint.next

          expected = checkpoint.next
          message =
            if !expected.nil? && !first.nil?
              "resume refused: the checkpoint at #{checkpoint.at} expects record #{expected} next, the tail begins at #{first}"
            elsif !expected.nil?
              "resume refused: the checkpoint at #{checkpoint.at} expects record #{expected} next, the tail is empty"
            elsif !first.nil?
              "resume refused: the checkpoint at #{checkpoint.at} ends the log, the tail begins at #{first}"
            else
              "resume refused: the tail does not follow the checkpoint"
            end
          raise refuse(message)
        end

        def size : Int32
          @records.size
        end

        def empty? : Bool
          @records.empty?
        end

        def [](index : Int32) : Crig::Effect::EffectRecord
          @records[index]
        end

        def each(& : Crig::Effect::EffectRecord ->) : Nil
          @records.each { |record| yield record }
        end

        # The fields upstream writes, and nothing else: an unknown top-level key
        # is refused (upstream `deny_unknown_fields`).
        def to_json(json : JSON::Builder) : Nil
          json.object do
            json.field "header" { @header.to_json(json) }
            json.field "records" do
              json.array { @records.each(&.to_json(json)) }
            end
          end
        end

        def self.new(pull : JSON::PullParser) : self
          header = nil.as(Header?)
          records = nil.as(Array(Crig::Effect::EffectRecord)?)
          pull.read_object do |key|
            case key
            when "header" then header = Header.new(pull)
            when "records"
              read = [] of Crig::Effect::EffectRecord
              pull.read_array { read << Crig::Effect::EffectRecord.new(pull) }
              records = read
            else
              raise Crig::ProviderError.response("unknown field `#{key}` in an effect log")
            end
          end
          if header.nil? || records.nil?
            raise Crig::ProviderError.response("An effect log requires its header and records")
          end

          new(header, records)
        end

        def self.from_json(string : String) : self
          new(JSON::PullParser.new(string))
        end

        # A refusal crosses as the unified provider failure carrying its report,
        # so a caller reads the kind and the message the way it reads any other
        # failure (upstream returns the `ErrorReport`).
        private def self.refuse(message : String) : Crig::ProviderError
          Crig::ProviderError.relayed(Crig::ErrorReport.new(Crig::ErrorKind::Internal, message))
        end
      end
    end
  end
end
