# v0.42 Phase 6 capability-surface audit

The Phase 6 capability work introduces no Crystal-specific intentional
divergence. Each upstream capability has a Crystal implementation and an
isolated spec:

- Venice completion, streaming, embeddings, image generation, TTS, and ASR:
  `vendor/rig/crates/rig-core/src/providers/venice/{client,completion,embedding,image_generation,audio_generation,transcription}.rs`.
- Cohere image embeddings:
  `vendor/rig/crates/rig-core/src/providers/cohere/embeddings.rs`.
- Voyage embedding request options:
  `vendor/rig/crates/rig-core/src/providers/voyageai.rs`.
- Loader, vector-store, and Doubleword public behavior:
  `vendor/rig/crates/rig-core/src/{loaders,vector_store,embeddings}.rs`.

`output_dtype` for Voyage embeddings remains unavailable because upstream itself
documents it as a TODO: quantized responses are integer vectors while the
shared embedding contract is `Vec<f64>` (`src/providers/voyageai.rs`,
`EmbeddingOptions`). This is not a Crystal divergence and must not be exposed
until both implementations have a compatible non-float response contract.

No Phase 6 item depends on a Rust-only runtime or ecosystem integration. Any
future such omission must be added here with its exact upstream source path,
observable behavioral impact, and a corresponding inventory reference.
