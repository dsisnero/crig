require "./effect/handler_key"
require "./effect/key_parts"
require "./effect/effect_family"
require "./effect/embed_modality"
require "./effect/tool_embedding_descriptor"
require "./effect/family_descriptor"
require "./effect/handler_descriptor"
require "./effect/row_gap"
require "./effect/row_diff"
require "./effect/effect_row"
require "./effect/effect_id"
require "./effect/delivery_kind"
require "./effect/delivery"
require "./effect/retrieved_documents"
require "./effect/memory_outcome"
require "./effect/embed_outputs"
require "./effect/outcome"
require "./effect/embed_inputs"
require "./effect/rerank_request"
require "./effect/memory_op"
require "./effect/retrieve_query"
require "./effect/effect_kind"
require "./effect/effect_record"
require "./effect/tool_call_request"
require "./effect/custom_effect"
require "./effect/family"

module Crig
  # Effect vocabulary (upstream `effect`, #2538): the keys a handler is
  # registered under, the family each serves, the row a dispatch requires, and
  # the request/answer wire forms a dispatch carries.
  #
  # **No scheduler ships** (`plans/v43.md`, Phase 12's dated *Packaging
  # decisions*). Upstream's dispatch half lives in `rig-agent`'s bus and
  # `rig-ecs`, neither of which is the parity target, so what this module holds
  # is vocabulary plus wire forms. The family *behavior* (`wrap`/`unwrap`/
  # `mismatch`, `CustomEffect`) arrives with `src/crig/effect/family.cr`; the
  # Rust family markers are Rust type-system devices and are recorded as
  # divergences rather than transcribed.
  module Effect
    # A key for a completion handler: `model:<label>`.
    def self.model_key(label : String) : HandlerKey
      HandlerKey.from("model:#{label}")
    end

    # A key for a tool handler: `tool:<name>`.
    def self.tool_key(name : String) : HandlerKey
      HandlerKey.from("tool:#{name}")
    end

    # A key for an embedding handler: `embed:<label>`.
    def self.embed_key(label : String) : HandlerKey
      HandlerKey.from("embed:#{label}")
    end

    # A key for a rerank handler: `rerank:<label>`.
    def self.rerank_key(label : String) : HandlerKey
      HandlerKey.from("rerank:#{label}")
    end

    # A key for a labelled memory handler: `memory:<label>`. An agent's own
    # memory is registered under the bare `memory` key.
    def self.memory_key(label : String) : HandlerKey
      HandlerKey.from("memory:#{label}")
    end

    # A key for a labelled retrieval handler: `retrieve:<label>`. An agent's
    # own index is registered under the bare `retrieve` key.
    def self.retrieve_key(label : String) : HandlerKey
      HandlerKey.from("retrieve:#{label}")
    end
  end
end
