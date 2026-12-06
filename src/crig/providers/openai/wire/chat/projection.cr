require "json"
require "../../../../observe/adapter_event"
require "../../../../observe/adapter_usage"
require "../../../../observe/adapter_verdict"
require "../../../../observe/observation_sink"
require "../../../../observe/observed_error"

module Crig
  module Providers
    module OpenAI
      module Wire
        module Chat
          # Reads a Chat Completions payload's observation facts before
          # normalization discards them (upstream `ChatDecoder::project`,
          # #2502): the usage snapshot, the provider's verdict and model, the
          # response id, and any in-band error envelope. It is called for the
          # unary reply and for every stream frame.
          #
          # Every field is optional: a chunk carries a delta, the terminal chunk
          # (or the reply) carries usage and a finish reason, and `[DONE]` is
          # not JSON at all (a caller never projects it).
          module Projection
            # The projector `Encoded#with_projection` carries.
            PROJECT = ->(payload : Bytes, sink : Crig::Observe::ObservationSink) do
              project(payload, sink)
            end

            def self.project(payload : Bytes, sink : Crig::Observe::ObservationSink) : Nil
              object = begin
                Crig::JSONUtils.parse_full_width(String.new(payload)).as_h?
              rescue JSON::ParseException
                nil
              end
              return unless object

              if usage = object["usage"]?.try(&.as_h?)
                sink.emit(Crig::Observe::AdapterEvent.usage(usage_snapshot(usage)))
              end

              # Every chunk names the model; only the chunk carrying a finish
              # reason is a verdict, so the model rides with it rather than on
              # each delta. The id lands on the terminal verdict or waits for
              # the next one.
              finish = finish_reason(object)
              verdict = if finish
                          Crig::Observe::AdapterVerdict.new(
                            finish_reason: sink.scrub(finish),
                            model: object["model"]?.try(&.as_s?).try { |model| sink.scrub(model) },
                          )
                        else
                          Crig::Observe::AdapterVerdict.new
                        end
              response_id = object["id"]?.try(&.as_s?).try { |id| sink.scrub(id) }
              sink.provider(verdict, response_id)

              if error = object["error"]?
                Crig::Observe::ObservedError.from_json_value(error).try(&.emit(sink))
              end
            end

            private def self.usage_snapshot(usage : Hash(String, JSON::Any)) : Crig::Observe::AdapterUsage
              Crig::Observe::AdapterUsage.new(
                input_tokens: Crig::Observe.lenient_count(usage["prompt_tokens"]?),
                output_tokens: Crig::Observe.lenient_count(usage["completion_tokens"]?),
                total_tokens: Crig::Observe.lenient_count(usage["total_tokens"]?),
                cached_input_tokens: Crig::Observe.lenient_count(
                  usage["prompt_tokens_details"]?.try(&.as_h?).try(&.["cached_tokens"]?)
                ),
                reasoning_tokens: Crig::Observe.lenient_count(
                  usage["completion_tokens_details"]?.try(&.as_h?).try(&.["reasoning_tokens"]?)
                ),
              )
            end

            private def self.finish_reason(object : Hash(String, JSON::Any)) : String?
              choice = object["choices"]?.try(&.as_a?).try(&.first?)
              choice.try { |value| value["finish_reason"]?.try(&.as_s?) }
            end
          end
        end
      end
    end
  end
end
