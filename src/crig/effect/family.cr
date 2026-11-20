require "json"
require "./custom_effect"
require "./effect_family"
require "./effect_kind"
require "./outcome"
require "./tool_call_request"
require "../completion/request"
require "../completion/completion_response"
require "../error_kind"
require "../error_report"
require "../provider_error"
require "../rerank"
require "../tool/output"
require "../tool/result"

module Crig
  module Effect
    # The seven family markers and the typed bridge between a request/answer pair
    # and the wire (upstream `effect::family`, #2538).
    #
    # **The divergence, on record** (`plans/v43.md`, **Packaging decisions**).
    # Upstream seals a `Family` trait with associated `Request`/`Answer` types and
    # names each family as a zero-sized marker struct; `Served` is a marker trait
    # carrying `SERVED: Option<EffectFamily>`, and `Sealed` keeps hosts from adding
    # families. Crystal has no trait sealing, no associated types and no marker
    # carried in a type parameter, so:
    #
    # - each family is a **module** that names its `EffectFamily` (`family`) and
    #   answers the pair upstream's trait declares — `wrap` moves a typed request
    #   onto the wire, `unwrap` reads a typed answer back out of it;
    # - a family mismatch is upstream's report, `expected a <family> outcome, the
    #   handler answered <family>`, as an internal failure;
    # - a host extends the protocol through `CustomEffect` and `Family::Custom`,
    #   exactly as upstream says, never with a new family.
    module Family
      # The completion request a typed dispatch takes.
      alias CompletionRequest = Crig::Completion::Request::CompletionRequest
      # The completion answer a typed dispatch resolves to (the erased response the
      # bus carries — see `Outcome`'s decision).
      alias CompletionAnswer = Crig::Completion::CompletionResponse(JSON::Any)
      # The tool answer a typed dispatch resolves to.
      alias ToolAnswer = Crig::Tool::ToolResult
      # The embedding answer a typed dispatch resolves to.
      alias EmbedAnswer = EmbedOutputs
      # The reranking answer a typed dispatch resolves to.
      alias RerankAnswer = Crig::RerankResponse
      # The memory answer a typed dispatch resolves to.
      alias MemoryAnswer = MemoryOutcome
      # The retrieval answer a typed dispatch resolves to.
      alias RetrieveAnswer = RetrievedDocuments

      # The report a family gives for an outcome of another family (upstream
      # `Family::mismatch`): an internal failure naming both.
      def self.mismatch_report(family : EffectFamily, outcome : Outcome) : Crig::ErrorReport
        Crig::ErrorReport.new(
          Crig::ErrorKind::Internal,
          "expected a #{family.name} outcome, the handler answered #{outcome.family.name}",
        )
      end

      # The completion family: a unary completion (a streaming dispatch is the
      # model's own stream, not a typed request).
      module Completion
        def self.family : EffectFamily
          EffectFamily::Completion
        end

        def self.wrap(request : CompletionRequest) : EffectKind
          EffectKind.completion(request, false)
        end

        def self.unwrap(outcome : Outcome) : CompletionAnswer
          response = outcome.completion
          return response if response

          raise Crig::ProviderError.relayed(Family.mismatch_report(family, outcome))
        end
      end

      # The tool family: the name and the raw arguments the model produced.
      module Tool
        def self.family : EffectFamily
          EffectFamily::Tool
        end

        def self.wrap(request : ToolCallRequest) : EffectKind
          EffectKind.tool_call(request.name, request.args)
        end

        def self.unwrap(outcome : Outcome) : ToolAnswer
          result = outcome.tool_result
          return result if result

          raise Crig::ProviderError.relayed(Family.mismatch_report(family, outcome))
        end
      end

      # The embedding family.
      module Embed
        def self.family : EffectFamily
          EffectFamily::Embed
        end

        def self.wrap(inputs : EmbedInputs) : EffectKind
          EffectKind.embed(inputs)
        end

        def self.unwrap(outcome : Outcome) : EmbedAnswer
          outputs = outcome.embeddings
          return outputs if outputs

          raise Crig::ProviderError.relayed(Family.mismatch_report(family, outcome))
        end
      end

      # The reranking family.
      module Rerank
        def self.family : EffectFamily
          EffectFamily::Rerank
        end

        def self.wrap(request : RerankRequest) : EffectKind
          EffectKind.rerank(request)
        end

        def self.unwrap(outcome : Outcome) : RerankAnswer
          response = outcome.reranked
          return response if response

          raise Crig::ProviderError.relayed(Family.mismatch_report(family, outcome))
        end
      end

      # The conversation-memory family.
      module Memory
        def self.family : EffectFamily
          EffectFamily::Memory
        end

        def self.wrap(op : MemoryOp) : EffectKind
          EffectKind.memory(op)
        end

        def self.unwrap(outcome : Outcome) : MemoryAnswer
          answer = outcome.memory
          return answer if answer

          raise Crig::ProviderError.relayed(Family.mismatch_report(family, outcome))
        end
      end

      # The retrieval family.
      module Retrieve
        def self.family : EffectFamily
          EffectFamily::Retrieve
        end

        def self.wrap(query : RetrieveQuery) : EffectKind
          EffectKind.retrieve(query)
        end

        def self.unwrap(outcome : Outcome) : RetrieveAnswer
          documents = outcome.documents
          return documents if documents

          raise Crig::ProviderError.relayed(Family.mismatch_report(family, outcome))
        end
      end

      # The family of one host-defined effect `E` (upstream `family::Custom<E>`):
      # it dispatches `EffectKind::Custom` under `E.kind` and answers whatever
      # `E.decode_answer` gives.
      module Custom
        def self.family : EffectFamily
          EffectFamily::Custom
        end

        # Reject an unencodable request before dispatch, so no handler and no log
        # receives an effect without a wire representation.
        def self.wrap(effect : E) : EffectKind forall E
          payload = JSON.parse(effect.to_json)
          EffectKind.custom(E.kind, payload)
        rescue error : Exception
          raise Crig::ProviderError.relayed(
            Crig::ErrorReport.new(
              Crig::ErrorKind::Request,
              "the `#{E.kind}` effect did not serialize: #{error.message}",
              retryable: false,
            ),
          )
        end

        # The declared answer, or the report for a payload that is not one. The
        # answer's own type is the host's (`E.decode_answer`), so a caller narrows
        # what it gets back — upstream binds it as `E::Answer`.
        def self.unwrap(type : E.class, outcome : Outcome) : Object forall E
          payload = outcome.custom
          unless payload
            raise Crig::ProviderError.relayed(Family.mismatch_report(family, outcome))
          end

          E.decode_answer(payload)
        rescue error : Crig::ProviderError
          raise error
        rescue error : Exception
          raise Crig::ProviderError.relayed(
            Crig::ErrorReport.new(
              Crig::ErrorKind::Internal,
              "the answer to the `#{E.kind}` effect did not deserialize: #{error.message}",
              retryable: false,
            ),
          )
        end
      end

      # A handler with no one family (upstream `family::Dynamic`): a replayer
      # answering whatever its log holds, or an erased handler forwarding to
      # whatever it wraps. The port states "no family" as `nil`, not as a marker.
      module Dynamic
        def self.family : EffectFamily?
          nil
        end
      end
    end
  end
end
