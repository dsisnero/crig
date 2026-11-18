require "log"
require "json"

module Crig
  module Providers
    module Internal
      # A rig logging target for `Internal.trace_json` (upstream
      # `providers/internal/mod.rs::LogTarget`). An enum rather than a string so
      # the dispatch is total: a target cannot exist without naming the source
      # it logs under.
      enum LogTarget
        # An encoded completions request body.
        Completions
        # A streamed frame or event.
        Streaming
      end

      # The stdlib log source a target logs under.
      #
      # Upstream's targets are `tracing` literals (`rig::completions`,
      # `rig::streaming`). Crystal's `Log` names a source as a dotted hierarchy
      # (that is what `Log.setup("rig.*", :trace)` matches), so the port spells
      # them `rig.completions` and `rig.streaming`. A host enables one with
      # `Log.for("rig.completions").level = :trace`.
      def self.source_for(target : LogTarget) : String
        case target
        in .completions? then "rig.completions"
        in .streaming?   then "rig.streaming"
        end
      end

      # Trace-log a request body as pretty-printed JSON under one of rig's
      # logging targets (upstream `providers/internal/mod.rs::trace_json`).
      #
      # Infallible, and free when trace is off: the body is formatted inside the
      # log block, which Crystal does not call unless the source admits `Trace`.
      # Nothing here can fail for a `JSON::Any`, which is upstream's "does
      # nothing when the value fails to serialize" by construction.
      def self.trace_json(target : LogTarget, label : String, value : JSON::Any) : Nil
        log = Log.for(source_for(target))
        # The stdlib emits a severity when `level <= severity`; for `Trace`
        # that means the source has to be at `Trace` itself.
        return unless log.level.trace?

        log.trace { "#{label}: #{value.to_pretty_json}" }
      end

      # A wire that keeps its body as JSON text passes the text, so an off
      # target never re-reads (or even parses) the body it already built.
      def self.trace_json(target : LogTarget, label : String, body : String) : Nil
        log = Log.for(source_for(target))
        return unless log.level.trace?

        log.trace { "#{label}: #{JSON.parse(body).to_pretty_json}" }
      end
    end
  end
end
