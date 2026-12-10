require "json"
require "../../completion/model_ref"
require "../../completion/provider_capabilities"
require "../../effect/effect_family"
require "../../effect/effect_kind"
require "../../effect/effect_record"
require "../../effect/family_descriptor"
require "../../effect/handler_descriptor"
require "../../error_kind"
require "../../error_report"
require "../../provider_error"
require "../../serve/dispatch"
require "../../serve/reply"
require "../../serve/serve"
require "../../tool/extensions"
require "../../tool/published_context"
require "./log"
require "./replay_refusals"
require "./replayed_stream"
require "./request_check"

module Crig
  module Cassette
    module EffectLog
      # A handler that replays one key's recorded dispatches, checking each
      # incoming request against the recorded one and answering with the recorded
      # outcome (upstream `EffectLogReplayer`).
      #
      # `for_key` consumes records in recorded order, for runtimes that mint new
      # ids; `for_key_by_id` consumes them by their recorded ids, whatever order
      # they arrive in.
      #
      # The replayer is the handler *beneath* the application's layers: it keeps
      # the recorded family (a model's identity and capabilities) but advertises
      # no layer, because the program reapplies its own middleware.
      class Replayer < Crig::Serve::Serve
        # The fallback diagnostic for a tail that does not follow its checkpoint.
        MISSING_STREAM_SLOT = "replay requires a tool-result publication slot"

        getter key : Crig::Effect::HandlerKey
        getter family : Crig::Effect::EffectFamily

        @descriptor : Crig::Effect::HandlerDescriptor
        @by_position : Array(Crig::Effect::EffectRecord)
        @by_id : Hash(Crig::Effect::EffectId, Crig::Effect::EffectRecord)
        @positional : Bool
        @stream_errors : Hash(Crig::Effect::EffectId, Array(RecordedStreamError))
        @check : RequestCheck
        @refusals : ReplayRefusals?
        @mutex : Mutex

        private def initialize(
          @key : Crig::Effect::HandlerKey,
          @family : Crig::Effect::EffectFamily,
          @descriptor : Crig::Effect::HandlerDescriptor,
          @by_position : Array(Crig::Effect::EffectRecord),
          @by_id : Hash(Crig::Effect::EffectId, Crig::Effect::EffectRecord),
          @positional : Bool,
          @stream_errors : Hash(Crig::Effect::EffectId, Array(RecordedStreamError)),
          @check : RequestCheck = RequestCheck::Payload,
          @refusals : ReplayRefusals? = nil,
        )
          @mutex = Mutex.new(:reentrant)
        end

        # An ordered replayer for `key`, validating the log header. Required keys
        # without records answer divergence on dispatch; a key nothing describes
        # is a handler-unavailable refusal.
        def self.for_key(log : Log, key : Crig::Effect::HandlerKey) : self
          records = records_of(log, key)
          describing(log, key, records.first?, records, false)
        end

        # A replayer for `key` answering by id.
        def self.for_key_by_id(log : Log, key : Crig::Effect::HandlerKey) : self
          records = records_of(log, key)
          describing(log, key, records.first?, records, true)
        end

        # `key`'s records in the recorder's observed serve order.
        private def self.records_of(log : Log, key : Crig::Effect::HandlerKey) : Array(Crig::Effect::EffectRecord)
          log.records.select { |record| record.key == key }
        end

        private def self.describing(
          log : Log,
          key : Crig::Effect::HandlerKey,
          first : Crig::Effect::EffectRecord?,
          records : Array(Crig::Effect::EffectRecord),
          by_id : Bool,
        ) : self
          check_header(log)
          family, described =
            if installed = log.header.handlers.find { |handler| handler.key == key }
              {installed.family.family, installed.family}
            elsif !first.nil?
              {first.kind.family, describe(key, first.kind, log)}
            else
              needed = required_family(log, key)
              if needed.nil?
                raise refusal(
                  Crig::ErrorKind::HandlerUnavailable,
                  "`#{key}` has no records in the log, no entry in its handler table and no place in its required row: nothing describes it",
                )
              end
              {needed, describe_required(key, needed, log)}
            end
          descriptor = Crig::Effect::HandlerDescriptor.new(key, described, [] of String)
          scoped_errors = log.header.stream_errors.select do |id, _|
            log.records.any? { |record| record.id == id && record.key == key }
          end
          new(
            key,
            family,
            descriptor,
            by_id ? [] of Crig::Effect::EffectRecord : records,
            by_id ? records.to_h { |record| {record.id, record} } : {} of Crig::Effect::EffectId => Crig::Effect::EffectRecord,
            !by_id,
            scoped_errors,
          )
        end

        # The family a required row names `key` as, in the log's own row first
        # and each scoped program's row after it.
        private def self.required_family(log : Log, key : Crig::Effect::HandlerKey) : Crig::Effect::EffectFamily?
          family = log.header.required.get(key)
          return family unless family.nil?

          log.header.programs.each_value do |program|
            found = program.required.get(key)
            return found unless found.nil?
          end
          nil
        end

        # The same replayer comparing requests as `check` says.
        def checking(check : RequestCheck) : self
          @check = check
          self
        end

        # Also signal newly generated request/publication refusals to a delivery
        # scheduler. Recorded error outcomes never signal a refusal.
        def reporting_refusals(refusals : ReplayRefusals) : self
          @refusals = refusals
          self
        end

        # The mode this replayer compares requests in.
        def check : RequestCheck
          @check
        end

        # Replayers in record first-appearance order, followed by missing keys
        # from the required and scoped rows.
        def self.for_log(log : Log) : Array(self)
          check_header(log)
          keys_of(log).map { |key| for_key(log, key) }
        end

        # `for_log` with every replayer answering by id.
        def self.for_log_by_id(log : Log) : Array(self)
          check_header(log)
          keys_of(log).map { |key| for_key_by_id(log, key) }
        end

        private def self.keys_of(log : Log) : Array(Crig::Effect::HandlerKey)
          keys = [] of Crig::Effect::HandlerKey
          log.each do |record|
            keys << record.key unless keys.includes?(record.key)
          end
          rows = [log.header.required] + log.header.programs.values.map(&.required)
          rows.each do |row|
            row.keys.each do |key|
              keys << key unless keys.includes?(key)
            end
          end
          keys
        end

        # Validate stream error positions, consistent key families and
        # descriptors, and descriptor coverage for scoped programs (upstream
        # `check_header`).
        def self.check_header(log : Log) : Nil
          log.header.stream_errors.each do |id, errors|
            record = log.records.find { |candidate| candidate.id == id && candidate.kind.streams? }
            events = record.try(&.events)
            if events.nil?
              raise refusal(
                Crig::ErrorKind::Divergence,
                "stream errors for #{id} require a kept stream record",
              )
            end
            total = events.size + errors.size
            invalid = errors.any? { |error| error.item >= total } ||
                      errors.each_cons(2).any? { |pair| pair[0].item >= pair[1].item }
            if invalid
              raise refusal(
                Crig::ErrorKind::Divergence,
                "invalid stream error positions for #{id}",
              )
            end
          end

          families = {} of Crig::Effect::HandlerKey => Crig::Effect::EffectFamily
          rows = [log.header.signature, log.header.required] +
                 log.header.programs.values.map(&.required)
          rows.each do |row|
            row.iter.each { |(key, family)| remember_family(families, key, family) }
          end
          log.header.handlers.each do |descriptor|
            remember_family(families, descriptor.key, descriptor.family.family)
          end
          log.each { |record| remember_family(families, record.key, record.kind.family) }

          descriptors = {} of Crig::Effect::HandlerKey => Crig::Effect::HandlerDescriptor
          log.header.handlers.each do |descriptor|
            previous = descriptors[descriptor.key]?
            if previous && previous.to_json != descriptor.to_json
              raise refusal(
                Crig::ErrorKind::Internal,
                "replay refused: conflicting descriptors for `#{descriptor.key}`",
              )
            end
            descriptors[descriptor.key] = descriptor
          end
          log.header.programs.each do |scope, program|
            program.required.keys.each do |key|
              unless descriptors.has_key?(key)
                raise refusal(
                  Crig::ErrorKind::HandlerUnavailable,
                  "replay refused: scope `#{scope}` requires `#{key}` but its recorded descriptor is missing",
                )
              end
            end
          end
        end

        # Name `key`'s family, refusing a key the log describes two ways.
        private def self.remember_family(
          families : Hash(Crig::Effect::HandlerKey, Crig::Effect::EffectFamily),
          key : Crig::Effect::HandlerKey,
          family : Crig::Effect::EffectFamily,
        ) : Nil
          previous = families[key]?
          if previous && previous != family
            raise refusal(
              Crig::ErrorKind::Internal,
              "replay refused: conflicting families for `#{key}`: #{previous} and #{family}",
            )
          end
          families[key] = family
        end

        # Records not yet replayed.
        def remaining : Int32
          @mutex.synchronize do
            @positional ? @by_position.size : @by_id.size
          end
        end

        # -- The serve interface ---------------------------------------------

        def descriptor : Crig::Effect::HandlerDescriptor
          @descriptor
        end

        def serve(kind : Crig::Effect::EffectKind, dispatch : Crig::Serve::Dispatch) : Crig::Serve::Reply
          record, missing = take_record(dispatch.id)
          return Crig::Serve::Reply.failure(refuse(divergence(missing))) if record.nil?

          recorded = record
          if what = divergence_under(@check, recorded.kind, kind)
            return Crig::Serve::Reply.failure(refuse(divergence(
              "`#{@key}` recorded #{recorded.kind.name} (#{recorded.id}) but received #{kind.name}: #{what}",
            )))
          end

          if output = recorded.tool_output
            published = dispatch.scope(Crig::Tool::PublishedContext)
            if published.nil?
              return Crig::Serve::Reply.failure(refuse(divergence(MISSING_STREAM_SLOT)))
            end
            context = dispatch.scope(Crig::Tool::ToolContext).try(&.for_dispatch) || Crig::Tool::ToolContext.new
            published.publish(context.with_result_context(output))
          end

          events = recorded.events
          errors = @stream_errors[recorded.id]? || [] of RecordedStreamError
          if !events.nil? && dispatch.stream?
            return Crig::Serve::Reply.stream(ReplayedStream.new(recorded, errors))
          end

          Crig::Serve::Reply.answered(recorded.outcome)
        end

        # The next record this dispatch answers from, and — when there is none —
        # the diagnostic that says why.
        private def take_record(id : Crig::Effect::EffectId) : Tuple(Crig::Effect::EffectRecord?, String)
          @mutex.synchronize do
            if @positional
              return {nil, "`#{@key}` received a dispatch after its log ran out"} if @by_position.empty?

              {@by_position.shift, ""}
            else
              record = @by_id.delete(id)
              return {record, ""} unless record.nil?

              {nil, "`#{@key}` received a dispatch as #{id}, and the log has no record of that id"}
            end
          end
        end

        # A generated refusal, signalled to a scheduler when one is attached.
        private def refuse(report : Crig::ErrorReport) : Crig::ErrorReport
          @refusals.try(&.report(report))
          report
        end

        private def divergence(message : String) : Crig::ErrorReport
          Crig::ErrorReport.new(Crig::ErrorKind::Divergence, "replay divergence: #{message}")
        end

        # A refusal as the unified failure that carries it, so a class method can
        # raise it (upstream returns the report).
        private def self.refusal(kind : Crig::ErrorKind, message : String) : Crig::ProviderError
          Crig::ProviderError.relayed(Crig::ErrorReport.new(kind, message))
        end

        # -- Request comparison ----------------------------------------------

        # A diagnostic for a request mismatch, or nil when the two requests are
        # the same under `check`.
        private def divergence_under(check : RequestCheck, recorded : Crig::Effect::EffectKind, got : Crig::Effect::EffectKind) : String?
          canonical_recorded = with_canonical_args(recorded)
          canonical_got = with_canonical_args(got)
          case check
          in .payload?
            divergence(canonical_recorded, canonical_got)
          in .hash?
            recorded_hash = EffectLog.stable_hash(canonical_recorded)
            got_hash = EffectLog.stable_hash(canonical_got)
            return if recorded_hash == got_hash

            "hash #{format_hash(recorded_hash)} was recorded, #{format_hash(got_hash)} arrived"
          end
        end

        # `0x` and sixteen hex digits, as upstream's `{:#018x}`.
        private def format_hash(hash : UInt64) : String
          "0x#{hash.to_s(16).rjust(16, '0')}"
        end

        # The effect with a tool call's arguments in canonical key order and its
        # rig-issued call ids renamed in order of appearance, so a replay does not
        # diverge on key order or on the ids rig issued afresh alone.
        private def with_canonical_args(kind : Crig::Effect::EffectKind) : Crig::Effect::EffectKind
          canonical = EffectLog.canonical_local_ids(JSON.parse(kind.to_json))
          restored = begin
            Crig::Effect::EffectKind.new(JSON::PullParser.new(canonical.to_json))
          rescue
            kind
          end
          return restored unless restored.kind.tool_call?

          Crig::Effect::EffectKind.tool_call(
            restored.tool_name || "",
            EffectLog.canonical_tool_args(restored.args || ""),
          )
        end

        # A diagnostic for a request mismatch, or nil when the serialized requests
        # match (upstream `divergence`).
        private def divergence(recorded : Crig::Effect::EffectKind, got : Crig::Effect::EffectKind) : String?
          if recorded.family != got.family
            return "family #{recorded.family} was recorded, #{got.family} arrived"
          end
          if recorded.kind.tool_call? && got.kind.tool_call?
            recorded_name = recorded.tool_name || ""
            name = got.tool_name || ""
            if recorded_name != name
              return "tool `#{recorded_name}` was recorded, `#{name}` arrived"
            end
            if recorded.args != got.args
              return "arguments differ for `#{name}`: recorded `#{recorded.args}`, arrived `#{got.args}`"
            end
          end

          recorded_json = JSON.parse(recorded.to_json)
          got_json = JSON.parse(got.to_json)
          return if recorded_json == got_json

          first_difference(recorded_json, got_json, "payload")
        end

        # The path of the first differing field between two serialized payloads.
        private def first_difference(recorded : JSON::Any, got : JSON::Any, path : String) : String
          recorded_object = recorded.as_h?
          got_object = got.as_h?
          if recorded_object && got_object
            keys = (recorded_object.keys + got_object.keys).uniq.sort!
            keys.each do |key|
              left = recorded_object[key]?
              right = got_object[key]?
              if left.nil?
                return "#{path}.#{key} arrived but was not recorded" unless right.nil?
              elsif right.nil?
                return "#{path}.#{key} was recorded but did not arrive"
              elsif left != right
                return first_difference(left, right, "#{path}.#{key}")
              end
            end
            return "#{path} differs"
          end

          recorded_array = recorded.as_a?
          got_array = got.as_a?
          if recorded_array && got_array
            if recorded_array.size != got_array.size
              return "#{path} has #{recorded_array.size} recorded elements, #{got_array.size} arrived"
            end
            recorded_array.each_with_index do |value, index|
              other = got_array[index]
              return first_difference(value, other, "#{path}[#{index}]") if value != other
            end
            return "#{path} differs"
          end

          "#{path} differs: recorded `#{recorded}`, arrived `#{got}`"
        end

        # -- Descriptors ------------------------------------------------------

        # A descriptor for a required key nothing dispatched to. A family whose
        # metadata the row cannot carry is a handler-unavailable refusal.
        private def self.describe_required(
          key : Crig::Effect::HandlerKey,
          family : Crig::Effect::EffectFamily,
          log : Log,
        ) : Crig::Effect::FamilyDescriptor
          if installed = log.header.handlers.find { |descriptor| descriptor.key == key && descriptor.family.family == family }
            return installed.family
          end

          case family
          in .tool?
            parts = key.parts
            name = parts.kind == "tool" ? parts.label : nil
            if name.nil?
              raise gap(key, family, "the key does not name a tool")
            end
            advertised = advertised_tool(name, log)
            if advertised.nil?
              raise gap(key, family, "no recorded request advertises the tool")
            end
            Crig::Effect::FamilyDescriptor.tool(
              advertised.name,
              advertised.description || "",
              advertised.parameters,
            )
          in .completion?
            Crig::Effect::FamilyDescriptor.completion(
              Crig::Completion::ModelRef.new("replay:#{key}"),
              Crig::Completion::ProviderCapabilities.new,
            )
          in .memory?
            Crig::Effect::FamilyDescriptor.memory
          in .retrieve?
            Crig::Effect::FamilyDescriptor.retrieve
          in .embed?, .rerank?, .custom?
            # These families require modality, document limits, or custom labels
            # absent from the effect row.
            raise gap(key, family, "a descriptor of this family is not derivable from the row")
          end
        end

        private def self.gap(key : Crig::Effect::HandlerKey, family : Crig::Effect::EffectFamily, what : String) : Crig::ProviderError
          refusal(
            Crig::ErrorKind::HandlerUnavailable,
            "the required key `#{key}` (#{family}) cannot be described: #{what}; the log's handler table has no entry for it",
          )
        end

        # The family descriptors a record's own request derives.
        private def self.describe(
          key : Crig::Effect::HandlerKey,
          kind : Crig::Effect::EffectKind,
          log : Log,
        ) : Crig::Effect::FamilyDescriptor
          case kind.kind
          in .completion?
            Crig::Effect::FamilyDescriptor.completion(
              Crig::Completion::ModelRef.new("replay:#{key}"),
              Crig::Completion::ProviderCapabilities.new,
            )
          in .tool_call?
            name = kind.tool_name || ""
            advertised = advertised_tool(name, log)
            if advertised
              Crig::Effect::FamilyDescriptor.tool(
                advertised.name,
                advertised.description || "",
                advertised.parameters,
              )
            else
              Crig::Effect::FamilyDescriptor.tool(
                name,
                "replayed from the effect log under `#{key}`",
                JSON.parse(%({"type":"object"})),
              )
            end
          in .embed?
            modality = kind.inputs.try(&.images?) == true ? Crig::Effect::EmbedModality::Image : Crig::Effect::EmbedModality::Text
            Crig::Effect::FamilyDescriptor.embed("replay:#{key}", Int32::MAX, modality)
          in .rerank?
            Crig::Effect::FamilyDescriptor.rerank("replay:#{key}", Int32::MAX)
          in .memory?
            Crig::Effect::FamilyDescriptor.memory
          in .retrieve?
            Crig::Effect::FamilyDescriptor.retrieve
          in .custom?
            Crig::Effect::FamilyDescriptor.custom(kind.name)
          end
        end

        # The definition of the tool `name` as some completion request in `log`
        # advertised it.
        private def self.advertised_tool(name : String, log : Log) : Crig::Completion::ToolDefinition?
          log.records.each do |record|
            kind = record.kind
            next unless kind.kind.completion?

            request = kind.request
            next if request.nil?

            request.tools.find { |tool| tool.name == name }
          end
        end
      end
    end
  end
end
