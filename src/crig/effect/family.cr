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
    # **How the trait is spelled here** (upstream `Family`, plus `Served` and
    # `Sealed`). Upstream names a family as a zero-sized marker struct implementing a
    # sealed trait whose associated `Request`/`Answer` types move values to and from
    # the wire. Crystal has no zero-sized type parameter to carry a marker and no
    # associated types, so each family is a **module** that keeps the trait's three
    # pieces where they are checkable:
    #
    # - `family` is the `EffectFamily` value the marker's `FAMILY` const names;
    # - `wrap` and `unwrap` are *typed per family* — the `Request`/`Answer`
    #   association lives in their signatures, so wrapping a tool request as a
    #   completion is a compile error rather than a runtime check (a single
    #   `wrap(request : EffectKind | ToolCallRequest | …)` would accept it);
    # - a family mismatch is upstream's report, `expected a <family> outcome, the
    #   handler answered <family>`, as an internal failure.
    #
    # `Served`'s `SERVED: Option<EffectFamily>` is the descriptor's family here (the
    # divergence already on record) and "no one family" is `Dynamic.family` →
    # `nil`, an `EffectFamily?` union. `Sealed`'s job — hosts cannot add a family —
    # holds because `EffectFamily` is a closed enum and no API registers one: a host
    # extends the protocol through `CustomEffect` and `Family::Custom`, exactly as
    # upstream says.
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
        # receives an effect without a wire representation. The label is read first:
        # a host that never stated one is a defect to surface, not a bad request.
        def self.wrap(effect : E) : EffectKind forall E
          label = E.kind
          EffectKind.custom(label, serialized(effect, label))
        end

        # The declared answer, or the report for a payload that is not one. The
        # returns type is the host's declared answer — `E.decode_answer` is typed by
        # `CustomEffect(Answer)` — so this is upstream's `E::Answer` without a cast.
        def self.unwrap(type : E.class, outcome : Outcome) forall E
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

        # The request document, or the request-kind report a writer refuses at wrap.
        private def self.serialized(effect : E, label : String) : JSON::Any forall E
          JSON.parse(effect.to_json)
        rescue error : Exception
          raise Crig::ProviderError.relayed(
            Crig::ErrorReport.new(
              Crig::ErrorKind::Request,
              "the `#{label}` effect did not serialize: #{error.message}",
              retryable: false,
            ),
          )
        end
      end

      # A handler with no one family (upstream `family::Dynamic`, whose `SERVED` is
      # `None`): a replayer answering whatever its log holds, or an erased handler
      # forwarding to whatever it wraps. "No family" is the `EffectFamily?` union's
      # `nil`, which is what `Served::SERVED`'s `Option` states.
      module Dynamic
        def self.family : EffectFamily?
          nil
        end
      end
    end
  end
end
