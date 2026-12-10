require "json"
require "../completion/native/origin"
require "../effect/delivery"
require "../effect/effect_id"
require "../effect/effect_record"
require "../effect/effect_row"
require "../effect/handler_descriptor"
require "../error_kind"
require "../error_report"
require "../json_utils"
require "../serve/serving_policy"
require "./effect_log/program_identity"
require "./effect_log/recorded_stream_error"

module Crig
  module Cassette
    # Durable effect logs, checkpoints, recorders, and replay handlers (upstream
    # `rig_cassette::effect_log`): the one-step record of every effect a run
    # served, in dispatch order, and the replayer that answers a later run from
    # it — validating each request against the one recorded and refusing what
    # the log does not hold.
    #
    # A replayer supplies recorded data *beneath* the application's layers: it
    # keeps the recorded handler family (a model's identity and capabilities, a
    # tool's definition) but publishes no layer, because the program reapplies
    # its own middleware. Callers must exclude secrets and live capabilities from
    # durable tool outputs; the log keeps what a recorder was handed.
    module EffectLog
      # The checkpoint envelope format this port writes and reads. It versions
      # [Checkpoint], not [Header]: logs have no global format number.
      CHECKPOINT_FORMAT = 6_u32

      # The 64-bit FNV-1a hash of `value` serialized as JSON with recursively
      # sorted object keys (upstream `stable_hash`). Sorting makes identity
      # independent of the order a map's keys were inserted in, which is exactly
      # what a raw serialization preserves and a comparison must not depend on.
      def self.stable_hash(value) : UInt64
        json = Crig::JSONUtils.to_canonical_string(JSON.parse(value.to_json))
        hash = 0xcbf2_9ce4_8422_2325_u64
        json.each_byte do |byte|
          hash ^= byte.to_u64
          hash &*= 0x0000_0100_0000_01b3_u64
        end
        hash
      end

      # `log` with each rig-issued call id (a random uuid) renamed, in order of
      # first appearance, to a fixed one. Rig issues its ids afresh on every run,
      # so two runs that differ only in them record and replay the same log.
      def self.canonical_local_ids(log : JSON::Any) : JSON::Any
        ids = [] of String
        issued(log, ids)
        rewritten = rewrite_tree(log, ids, [] of String)
        rewritten
      end

      # Where an issued id was found: an object of one entry whose `local` key
      # holds a string.
      private def self.issued(value : JSON::Any, ids : Array(String)) : Nil
        case raw = value.raw
        when Hash
          if raw.size == 1
            local = raw["local"]?
            id = local.try(&.as_s?)
            if id && !ids.includes?(id)
              ids << id
            end
          end
          raw.each_value { |child| issued(child, ids) }
        when Array
          raw.each { |child| issued(child, ids) }
        end
      end

      # Every string of the tree with each issued id replaced by its fixed
      # spelling. Ids are marked first and the markers expanded afterwards, so a
      # fixed id that is also an issued one is never renamed twice.
      private def self.rewrite_tree(value : JSON::Any, ids : Array(String), order : Array(String)) : JSON::Any
        case raw = value.raw
        when String
          JSON::Any.new(rewrite_text(raw, ids, order))
        when Hash
          rewritten = {} of String => JSON::Any
          raw.each { |key, child| rewritten[key] = rewrite_tree(child, ids, order) }
          JSON::Any.new(rewritten)
        when Array
          JSON::Any.new(raw.map { |child| rewrite_tree(child, ids, order) })
        else
          value
        end
      end

      private def self.rewrite_text(text : String, ids : Array(String), order : Array(String)) : String
        marked = text
        ids.each do |id|
          next unless marked.includes?(id)

          index = order.index(id)
          if index.nil?
            order << id
            index = order.size - 1
          end
          marked = marked.gsub(id, "\u0000#{index}\u0000")
        end
        order.each_index do |index|
          marked = marked.gsub("\u0000#{index}\u0000", "00000000-0000-4000-8000-%012d" % index)
        end
        marked
      end

      # A tool call's JSON arguments with object keys sorted, or the text as it
      # is when it is not JSON. Two argument strings that differ only in key
      # order describe the same call, and which order a build emits is not the
      # call's identity.
      def self.canonical_tool_args(args : String) : String
        Crig::JSONUtils.to_canonical_string(JSON.parse(args))
      rescue JSON::ParseException
        args
      end
    end
  end
end

require "./effect_log/header"
require "./effect_log/checkpoint"
require "./effect_log/log"
require "./effect_log/request_check"
require "./effect_log/replay_refusals"
require "./effect_log/replayed_stream"
require "./effect_log/recorder"
require "./effect_log/replayer"
