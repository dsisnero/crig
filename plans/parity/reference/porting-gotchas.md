# Crystal porting gotchas

**Status: maintained reference.** Read only when this topic is relevant.
Current work and gate counts live in [the roadmap](../../parity.md).

### Crystal porting gotchas (learned the hard way; do not rediscover)

- **An instance variable's type is resolved before a later file's alias.** Writing
  `@liveness : LivenessFn?` in `src/crig/tool.cr` fails with "inferred to be Nil,
  but Nil alone provides no information" when `LivenessFn` is declared in a file
  that must load *after* it (every file opening the generic `Crig::Tool` namespace
  does). Spell the alias' expansion out in the ivar and name the alias in the doc
  comment. Method signatures are fine — only ivars are resolved eagerly.

- **An instance variable cannot be typed `Object` or `Reference`** (`can't use
  Object as the type of instance variable`), even though a local
  `Array(Object)` is legal and a *method* may return `Object`. Upstream's
  `Arc<dyn Any>` therefore becomes an abstract `ScopeBox` whose `ScopeOf(V)`
  holds the value at its own type, with `value : Object` as the return a reader
  narrows (`is_a?` then `as`) — see `src/crig/tool/scopes.cr`. The boxes share
  the attached objects, which is what the `Arc` clones did.

- **A single-file `crystal spec <file>` can crash the compiler, and that is not
  your change.** Crystal 1.22.3 hits `BUG: ... has no type` in codegen for some
  programs that the whole suite compiles, so `crystal spec spec/.../x_spec.cr`
  may abort while `make test` is green. Three shapes were caught doing it:
  virtual dispatch over an erased box (`ErasedModel`/`ErasedStream`, which is why
  both are proc boxes now — a box has no dispatch), a generic iterator
  instantiated per stream (`RelayIterator` became the concrete
  `RelayedIterator`), and a condition that tests a nilable struct directly
  (`x || raise`, `raise ... unless x`, `break if x.is_a?(Stop)` inside a
  `loop`). Diagnose a red spec by running the suite, and if a *new* instantiation
  is what crashes it, prefer a proc box or a named `.nil?` test over a `loop`
  that pulls a virtual iterator.
- **The erased layer is a box of calls, not a class hierarchy.** `ErasedModel`
  and `ErasedStream` hold procs (see above). Relaying is a *completion's*: the
  bus carries completion events and a completion response, so `DynModel#relay`
  is only ever typed for a completion handle, and `Streamed#into_relay` casts
  its fold for the same reason.


- **A divergence must be earned; a blocker is a plan item.** Diverging is only
  allowed when Crystal cannot express the behavior or does it better without
  changing what a caller observes (see `AGENTS.md` principle 2 and
  `docs/coding-guidelines.md`). Keeping a type upstream deleted — the v0.42
  `MistralTranscriptionResponse` was the last instance — is extra surface, not
  a port: retire it, or register it in the target phase's **Deferred into this
  phase** list with its upstream reference, its stand-in file and the spec that
  must stay green. Note it in the inventory as `intentional_divergence` only
  when it survives that test.
- **`include Trait(M)` needs `M` defined earlier in load order.** (The
  transcription family is retired; this still applies to the image- and
  audio-generation traits until their own retirement.) Reopening a
  client in a new file to `include Crig::TranscriptionClient(Crig::Providers::X::TranscriptionModel)`
  fails with `undefined constant ...::TranscriptionModel` when the model's file
  is required later in the same file (Groq's monolith hit this): require the
  model file *before* the include, or move the include into the file that
  requires it.
- **Media wires carry no dialect envelope hook.** Upstream's `encoded()` helper
  applies `quirks.hooks.modality_envelope` (only Copilot sets one), so its
  transcription/image/speech requests get the editor identity. The port keeps
  that envelope in the Copilot *client* (no dialect hooks — see `Dialects::COPILOT`)
  and its media wires follow the same rule; the Copilot client exposes no media
  models. `Embeddings`/`Models` and now `Transcriptions`/`Speech` take
  `with_headers` for a client's envelope (OpenRouter's app identity is the
  first media caller), so give a media wire `with_headers` rather than adding
  hooks. The image wire still has none — add it with its first such caller.

- **No associated types.** `Op::X` resolves only inside method bodies — never
  in instance-variable types, `abstract def` signatures, or
  superclass/parameter type positions. Thread parts as explicit type params:
  `Shared(Op, E, EndT, F)`, `Decoder(Op, DE, Frame, OutT)`,
  `Json(Op, EndT, OutT)`. `W::X` also fails in method signatures (it works in
  bodies), so pass a wire's parts explicitly.
- **`next` is a keyword.** The stream method is `next_item`
  (`src/crig/streaming/streamed.cr`).
- **`Exception` owns `@message`.** Use a different field name
  (`WireSlotCount#message_index`).
- **`Iterator#next` returns `T | Iterator::Stop`**, not nil.
- **`self` return type on a generic class method fails**; annotate the concrete
  type (e.g. `Opening(Frame)`).
- **Folds are structural, not traits.** A fold includes `Wire::Fold` and defines
  `absorb(event)` / `finish(end, reply)`; `Whole(Op)` requires
  `End == Response` in Crystal.
- **OpenAI Chat drops a reasoning-only assistant message** (it needs text or a
  tool call), so Chat encode specs must include text.
- **ameba** rejects `not_nil!` in `src` (use `.as(T)`), `return nil` in control
  expressions (bare `return`), and `else nil` in `case`; it also enforces
  cyclomatic complexity. Put `# ameba:disable Metrics/CyclomaticComplexity`
  immediately before the `def` (after any doc comments, not before them).
- **The full `crystal spec` run can abort mid-way under machine load**; re-run
  before treating it as a failure.
- **`finalize` is `Object#finalize`.** The GC finalizer hook owns that name, so
  a body-rewrite method must be `finalize_body` (a `finalize` taking a body
  fails to compile as a 0-arg destructor).
- **Enum predicates split camel-case.** `BodyRewrite::DeepSeek` is
  `deep_seek?`, `OpenRouter` is `open_router?`; a `case` over the enum must
  list every member or the compiler rejects it.
- **Crystal serializes a one-part system message as a bare block**
  (`{"type":"text","text":…}`), while upstream's `Message::System` always
  sends an array of blocks. Rewrites that touch system content (OpenRouter's
  prompt cache) rebuild the array form; do the same rather than mutating the
  bare block.
- **`shard.lock` is a pre-existing unrelated modification.** Never stage or
  commit it; stage explicit paths.
- **`x[k] = v if w = y` does not narrow `w`.** Crystal types the right-hand
  side from the declared method, not from the assignment in the condition, so a
  `String?` reaching a `String` parameter is an error. Bind it in a nested `if`.
- **A helper method cannot stand in for a namespace.** `private def ns = SomeType`
  returns the type as a *value*, so `ns::CONSTANT` is a compile error; use a
  top-level `private alias Ns = SomeType` in the spec instead.
- **Struct equality is structural**, which is what the dialect's "is this the
  registered definition" check relies on (`Dialects.by_name(name) == self`): a
  dialect built by `with_base_url` differs and refuses to persist by name.
- **A spec's private top-level helper reports a mismatched argument as
  "undefined method".** A `private def` at the top level is a private `Object`
  method callable from the spec's own classes, but a wrong literal type
  (passing `3` where the helper takes `Int64`) surfaces as `undefined method
  'helper' for Foo` on the enclosing class, not as an overload error: read the
  argument types before hunting for a scoping problem.
- **`OneOrMany.many` raises on an empty list** (and `StreamedTurn#choice` is
  one). A streamed reply's fold always carries at least its initial empty text
  item, so the driver never feeds `assembler.finish` an empty choice — which is
  what lets `StreamedResolution::Ignored` release a turn the model emptied.
- **Cleanup after a raising close.** Upstream `close_pending` returns
  `Result`, so it removes the buffered entry before returning the error.
  Crystal raises, so the removal lives in the `ensure` of a helper
  (`Turn#close_pending_slot`); anything after the raising call never runs.
- **`if x = @y` treats `false` as absent.** Crystal's `if value = @field` is a
  nil-check, but a `Bool?` field holding `false` also fails it — so an option a
  caller set to `false` silently disappears (hit twice: VoyageAI's
  `truncation: false`). When `false` is a value, bind it and test `.nil?`.
- **`JSON::SerializableError` *is* a `JSON::ParseException`.** A typed decode
  failure survives `.as(JSON::ParseException)` and any `rescue` written for
  parse errors, so a corrupt-frame slot that must hold a parse failure needs
  one built from the message, not the original object.
- **`Crig::Tool` is a generic module** (`Tool(Args, Output)` in
  `src/crig/tool.cr`). A file that opens `module Crig::Tool` must be loaded
  after that declaration, so a generic-agnostic file (the error report) may only
  *reference* `Tool::ToolErrorKind`, never require the tool's files.
- **An overloaded `self.new` can recurse.** A `self.new(api_key : String |
  Secret)` next to the auto-generated `new(Secret, String)` resolves to itself
  and overflows the stack; put the union in the single `initialize` instead.
- **Reaching an ivar through an accessor inside `initialize` breaks the
  "explicitly initialize" check.** Calling `self.api_key` (or any method reading
  `@secret`) *before* the later ivars are assigned fails with a message naming
  the **later** ivar ("this 'initialize' doesn't explicitly initialize
  `@base_url`"), even though its assignment is right there. Resolve the token
  into locals first, then assign the ivars in order.
- **`HTTP::Headers` has no `#keys`.** Iterate it (`each { |name, _| }`) to assert
  a header set.
- **A wire must `expose` a `Wire::Secret`, never interpolate it.** `"Bearer
  #{@provider.api_key}"` renders the sentinel and sends `Bearer [redacted]`; the
  reloaded-config sentinel cell caught exactly that in Cohere's chat wire, which
  is why every wire has one.
- **A spec transport that must produce a response's `raw` needs
  `Opened#with_document(...)`.** Frames alone leave `raw` nil, because
  `Driver::Model` takes `shared.document` from the transport, not from the
  frames.
- **The legacy provider reply types often require fields the recorded replies
  omit** — `Cohere::Meta#warnings`, `VoyageAI::Usage#prompt_tokens` — so a wire
  that reuses them fails on the recorded fixture. Read the wire's own reply
  shape (upstream's `CohereEmbeddingResponse`, `VoyageEmbeddingResponse`) instead
  of coupling to the legacy type.
- **Through `Driver::Model` an `EncodeError` arrives as `ProviderError`**
  (`"RequestError: …"`). To pin the encode failure itself, call `wire.encode`
  directly and assert `error.provider_error.kind.request?`; to prove nothing was
  sent, drive the wire through a recording transport and assert it recorded
  nothing.
- **A `case` over an enum with `when .a?, .b?` and no `else` types the result as
  nilable.** Add an `else` (or `in` with every member) before using the value.
- **ameba wants `getter?` for a `Bool` getter** (`has_more`), and flags a
  `Metrics/CyclomaticComplexity` disable unless *that* method trips it — prefer
  splitting an event dispatcher into one small handler per event over disabling.
- **`2_u64?` is not a literal.** Writing a nilable scalar as `2_u64?` inside a
  literal makes the parser read `?` as a ternary and fail with "unterminated
  tuple literal" or "expecting token '->'". Write the plain literal and let the
  declared type (`Array(Tuple(String, UInt64?))`) do the widening.
- **`JSON::ParseException.new` takes `(message, line, column)`.** There is no
  `(message, location)` overload; `pull.location` is a `{line, column}` tuple, so
  pass `pull.location[0], pull.location[1]`.
- **`x || raise E.new(a, b, c)` parses as `raise(E.new(a), b, c)`.** With a
  three-argument exception constructor the `raise` swallows the rest of the
  argument list and fails with "wrong number of arguments for 'raise'". Bind the
  value to a local and compare it, then raise, or give the constructor one
  argument in that position.
- **An implicit-path `case` narrows an enum, not a struct that holds one.**
  `case @provider in .registered?` fails with "undefined method" because the
  receiver is the struct; write `case provider.kind in .registered?` and read the
  struct's fields inside the branch.
- **ameba wants `unknown?`, never `is_unknown?`.** `Naming/PredicateName` flags
  an `is_`-prefixed predicate; the port's own idioms (`empty?`, `unknown?`) are
  the versions to use even where upstream spells `is_empty`/`is_unknown`.
