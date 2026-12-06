require "json"
require "../../observe/adapter_event"
require "../../observe/adapter_usage"
require "../../observe/adapter_verdict"
require "../../observe/observation_sink"

module Crig
  module Providers
    module Internal
      # Reads an embedding reply's observation facts before normalization
      # discards them (upstream #2502's per-wire `project` functions): the
      # usage counters the provider reported and the model it named.
      #
      # One projector serves every embedding wire because the vocabulary is the
      # same across them and the *positions* differ, not the facts: the OpenAI
      # family reports `usage.prompt_tokens`/`total_tokens`, VoyageAI
      # `usage.total_tokens`, Cohere `meta.billed_units.input_tokens`, and
      # Ollama `prompt_eval_count`; the model rides `model` (or is absent, in
      # which case nothing is stated). Sharing the reader is a mechanism
      # difference from upstream's one function per wire, not a behavioural one:
      # a field a provider did not state stays unreported.
      module EmbeddingProjection
        # The projector `Encoded#with_projection` carries.
        PROJECT = ->(payload : Bytes, sink : Crig::Observe::ObservationSink) do
          project(payload, sink)
        end

        def self.project(payload : Bytes, sink : Crig::Observe::ObservationSink) : Nil
          value = begin
            JSON.parse(String.new(payload)).as_h?
          rescue JSON::ParseException
            nil
          end
          return unless value

          usage = usage_of(value)
          sink.emit(Crig::Observe::AdapterEvent.usage(usage)) if reported?(usage)

          model = value["model"]?.try(&.as_s?).try { |model| sink.scrub(model) }
          sink.provider(Crig::Observe::AdapterVerdict.new(model: model)) if model
        end

        # The counters as the dialect states them: the OpenAI family's prompt
        # pair, VoyageAI's total, Cohere's billed input, Ollama's eval count. A
        # stated counter is forwarded; an absent one stays absent.
        private def self.usage_of(value : Hash(String, JSON::Any)) : Crig::Observe::AdapterUsage
          usage = value["usage"]?.try(&.as_h?) || {} of String => JSON::Any
          billed = value["meta"]?.try(&.as_h?).try(&.["billed_units"]?).try(&.as_h?) || {} of String => JSON::Any

          Crig::Observe::AdapterUsage.new(
            input_tokens: count(usage["prompt_tokens"]? || billed["input_tokens"]? || value["prompt_eval_count"]?),
            total_tokens: count(usage["total_tokens"]? || value["total_tokens"]?),
          )
        end

        # Whether the snapshot states any counter at all.
        private def self.reported?(usage : Crig::Observe::AdapterUsage) : Bool
          !usage.input_tokens.nil? || !usage.output_tokens.nil? || !usage.total_tokens.nil? ||
            !usage.cached_input_tokens.nil? || !usage.reasoning_tokens.nil? || !usage.tool_input_tokens.nil?
        end

        private def self.count(field : JSON::Any?) : UInt64?
          Crig::Observe.lenient_count(field)
        end
      end
    end
  end
end
