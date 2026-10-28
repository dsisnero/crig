require "json"
require "../../../../completion"
require "../../../../operation/finish"
require "../../completion"

module Crig
  module Providers
    module OpenAI
      module Wire
        module Chat
          # The provider's own terminal record for one chat-completions reply
          # (upstream `wire::dto::StreamingCompletionResponse`): what the
          # decoder writes onto a streamed response's `raw`, so a caller
          # reaches every provider field this wire does not normalize.
          #
          # Crystal keeps each field in the shape the wire sent it: `usage` is
          # the provider's own usage document rather than a typed `ChatUsage`,
          # and the provider-specific envelope fields are flattened into the
          # document, as upstream serializes them.
          struct StreamingCompletionResponse
            getter usage : JSON::Any?
            getter finish_reason : Crig::Completion::FinishReason?
            getter response_id : String?
            getter model : String?
            getter logprobs : JSON::Any?
            getter additional_params : JSON::Any?

            def initialize(
              @usage : JSON::Any? = nil,
              @finish_reason : Crig::Completion::FinishReason? = nil,
              @response_id : String? = nil,
              @model : String? = nil,
              @logprobs : JSON::Any? = nil,
              @additional_params : JSON::Any? = nil,
            )
            end

            # The document a streamed response carries as its `raw`: the
            # modeled terminal fields plus the provider-specific envelope
            # fields under `additional_params`, as upstream's
            # `StreamingCompletionResponse` serializes them. A field the reply
            # never reported is absent.
            def to_json_any : JSON::Any
              fields = {} of String => JSON::Any
              if usage = @usage
                fields["usage"] = usage
              end
              if reason = @finish_reason
                fields["finish_reason"] = JSON::Any.new(reason.to_wire)
              end
              if response_id = @response_id
                fields["response_id"] = JSON::Any.new(response_id)
              end
              if model = @model
                fields["model"] = JSON::Any.new(model)
              end
              if logprobs = @logprobs
                fields["logprobs"] = logprobs
              end
              if params = @additional_params
                fields["additional_params"] = params
              end
              JSON::Any.new(fields)
            end

            # The provider's end of the reply: normalized usage and terminal
            # metadata (upstream `StreamingCompletionResponse::into_finish`,
            # with the decoder's `to_normalized_for(&quirks)` applied to the
            # usage).
            def into_finish(reliable_reasoning_count : Bool = true) : Crig::Operation::Finish
              Crig::Operation::Finish.new(
                usage: normalized_usage(reliable_reasoning_count),
                reason: @finish_reason,
                response_id: @response_id,
                model: @model,
              )
            end

            private def normalized_usage(reliable_reasoning_count : Bool) : Crig::Completion::Usage
              document = @usage || return Crig::Completion::Usage.new

              OpenAIUsage.from_json(document.to_json).to_crig_usage(reliable_reasoning_count)
            end
          end
        end
      end
    end
  end
end
