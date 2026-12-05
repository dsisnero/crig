require "../spec_helper"

# Helpers for the typed provider-options cells (upstream
# `test_utils/provider_extensions.rs`, v0.44 #2750): the body a request's typed
# options contribute through the merge, the body a wire itself encodes, a
# recorded reply read out of a cassette, and the check that an options type
# writes no leaf the mapped options or the request own.
#
# A wire does not read `FinalBody` yet — that is Phase 5's one-step fold — so a
# cell that asserts what a provider's typed options contribute reads
# `FinalBody.request_params` over an empty base, and a cell that asserts what the
# request or a mapped option owns reads the wire's own encoder. When a provider
# phase adopts `FinalBody` the two halves meet in one call, as upstream's
# `encoded_body` is.

# A one-message request carrying `options` as their provider's entry.
def extension_request(
  options : Crig::Completion::Options::ExtensionOptions,
  additional_params : JSON::Any? = nil,
) : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("hi")],
    additional_params: additional_params,
  ).provider_option(options)
end

# What `options` contribute to `wire`'s body: the provider's shared section, then
# the section of the route the wire encodes. The base builder writes nothing,
# because these cells are about the provider layer alone.
def extension_body(
  wire,
  options : Crig::Completion::Options::ExtensionOptions,
  additional_params : JSON::Any? = nil,
) : Crig::Completion::Options::FinalBody
  Crig::Completion::Options::FinalBody.request_params(
    wire,
    extension_request(options, additional_params),
  ) do |_input|
    {} of String => JSON::Any
  end
end

# The JSON body `wire` itself encodes for `request` in `mode`, as the driver
# prepares and encodes it (upstream `encoded_body`). A prepared request is a
# value, so the prepared copy is what gets encoded.
def extension_encoded_body(
  wire,
  request : Crig::Completion::Request::CompletionRequest,
  mode : Crig::Wire::Mode,
) : JSON::Any
  prepared = Crig::Operation::Completion.new.prepare(request, wire)
  encoded = wire.encode(prepared, mode).as(Crig::Wire::Encoded)
  bytes = encoded.body.bytes
  raise "a completion wire's request carries a multipart body" if bytes.nil?

  JSON.parse(String.new(bytes))
end

# The reply body recorded for `scenario` in the pinned cassette corpus, read
# through the harness so a cell asserts against the bytes the provider sent
# rather than against a hand-written copy of them.
def extension_recorded_reply(scenario : String, index : Int32 = 0) : String
  Crig::Cassette.load(scenario).interactions[index].response.body
end

# The frames the recorded stream `scenario` states (upstream `recorded_stream`):
# the body framed by the content type the recording carries.
def extension_recorded_stream(scenario : String, index : Int32 = 0) : Array(Crig::HttpClient::WireFrame)
  reply = Crig::Cassette.load(scenario).interactions[index].response
  RawParity.framing(reply).split(reply.body.to_slice)
end

# The reply `body` folds to on `wire`, read as a unary answer: its bytes are the
# reply's document (upstream `reply_of`).
def extension_reply(
  wire,
  body : String,
  request : Crig::Completion::Request::CompletionRequest = extension_reply_request,
) : Crig::Completion::CompletionResponse(JSON::Any)
  Crig::Driver::Model.new(
    wire,
    WireSpecLocalTransport.new(
      [Crig::HttpClient::WireFrame.text(body)],
      document: JSON.parse(body),
    ),
  ).call(request)
end

# The reply `frames` fold to on `wire` (upstream `streamed_reply_of`).
def extension_streamed_reply(
  wire,
  frames : Array(Crig::HttpClient::WireFrame),
  request : Crig::Completion::Request::CompletionRequest = extension_reply_request,
) : Crig::Completion::CompletionResponse(JSON::Any)
  stream = Crig::Driver::Model.new(wire, WireSpecStreamTransport.new(frames)).stream(request)
  while stream.next_item
  end
  stream.finish
end

# The frames a hand-built chat stream states, one chunk per entry. Upstream's
# `chat_stream` appends the `[DONE]` terminator to the body it builds; here the
# caller states it, because a cell may pin a stream that stops without it.
def extension_chat_stream(chunks : Array(String)) : Array(Crig::HttpClient::WireFrame)
  chunks.map { |chunk| Crig::HttpClient::WireFrame.text(chunk) }
end

# A Chat Completions reply holding one assistant text, with `extra` merged over
# it, for a provider no recording covers (upstream `chat_reply`). The usage is
# the reply's own counter, so a cell that reports only a cost keeps the tokens
# beside it.
def extension_chat_reply(extra : JSON::Any) : String
  reply = JSON.parse(<<-JSON)
    {"id":"reply-1","object":"chat.completion","created":0,"model":"model",
     "choices":[{"index":0,"finish_reason":"stop",
                 "message":{"role":"assistant","content":"pong"}}],
     "usage":{"prompt_tokens":1,"completion_tokens":1,"total_tokens":2}}
    JSON
  extension_merge(reply, extra)
  reply.to_json
end

# Upstream's test merge: an object merges key by key, an array merges by index
# with the entries past its end appended, and any other value replaces the one
# it is merged over. Returns the merged value, which a parent stores back.
private def extension_merge(into : JSON::Any, over : JSON::Any) : JSON::Any
  if (into_fields = into.as_h?) && (over_fields = over.as_h?)
    over_fields.each do |key, value|
      existing = into_fields[key]?
      into_fields[key] = existing ? extension_merge(existing, value) : value
    end
    into
  elsif (into_items = into.as_a?) && (over_items = over.as_a?)
    over_items.each_with_index do |value, index|
      if existing = into_items[index]?
        into_items[index] = extension_merge(existing, value)
      else
        into_items << value
      end
    end
    into
  else
    over
  end
end

# The request the reply cells send: the reply is what they read, so it only has
# to be well formed.
def extension_reply_request : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("hi")],
  )
end

# The JSON pointer of every leaf of `value` under `at`: a scalar, an array or an
# empty object.
private def extension_leaves(value : JSON::Any, at : String, leaves : Set(String)) : Nil
  fields = value.as_h?
  if fields && !fields.empty?
    fields.each do |key, field|
      escaped = key.gsub('~', "~0").gsub('/', "~1")
      extension_leaves(field, "#{at}/#{escaped}", leaves)
    end
  else
    leaves << at
  end
end

# A request setting every field `CompletionRequest` owns.
private def extension_full_request(
  options : Crig::Completion::Options::GenerationOptions,
) : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("hi")],
    preamble: "be brief",
    tools: [
      Crig::Completion::ToolDefinition.new(
        "lookup",
        "look a thing up",
        JSON.parse(%({"type": "object", "properties": {"q": {"type": "string"}}})),
      ),
    ],
    tool_choice: Crig::Completion::ToolChoice.required,
    temperature: 0.5,
    max_tokens: 8192_i64,
    options: options.on_unsupported(Crig::Completion::Options::OnUnsupported::Ignore),
  )
end

# Every generation option one at a time, each a request a wire may refuse.
private def extension_option_variants : Array(Crig::Completion::Options::GenerationOptions)
  base = Crig::Completion::Options::GenerationOptions.new
  variants = [
    base.reasoning(Crig::Completion::Options::Reasoning.off),
    base.reasoning(Crig::Completion::Options::Reasoning.budget(1024)),
  ] of Crig::Completion::Options::GenerationOptions
  {% for effort in %w[Minimal Low Medium High XHigh Max] %}
    variants << base.reasoning(Crig::Completion::Options::Effort::{{ effort.id }})
  {% end %}
  {% for cache in %w[None Short Long] %}
    variants << base.cache(Crig::Completion::Options::CacheRetention::{{ cache.id }})
  {% end %}
  {% for tier in %w[Auto Default Flex Priority] %}
    variants << base.service_tier(Crig::Completion::Options::ServiceTier::{{ tier.id }})
  {% end %}
  variants << base.verbosity(Crig::Completion::Options::Verbosity::Low)
  variants << base.parallel_tool_calls(true)
  variants << base.top_p(0.5)
  variants << base.seed(7_u64)
  variants << base.stop(["END"])
  variants
end

# The leaves the request's own fields and every mapped generation option write on
# each of `wires`, in both modes. A request a wire refuses adds nothing.
private def extension_reserved_leaves(wires) : Set(String)
  reserved = Set(String).new
  generations = [Crig::Completion::Options::GenerationOptions.new]
  generations.concat(extension_option_variants)
  wires.each do |wire|
    generations.each do |options|
      request = extension_full_request(options)
      [Crig::Wire::Mode::Unary, Crig::Wire::Mode::Streaming].each do |mode|
        body = extension_encoded_body(wire, request, mode)
        extension_leaves(body, "", reserved)
      rescue
        # A request the wire refuses contributes no leaf, as upstream's `if let
        # Ok` skips it.
      end
    end
  end
  reserved
end

# Assert `options`, fully set, write no leaf the request or a mapped generation
# option writes on any of `wires`: no two typed knobs set the same JSON leaf. A
# provider leaf may sit beside a reserved one under the same object
# (`/reasoning/exclude` beside `/reasoning/effort`), never on it, above it or
# below it.
def extension_assert_no_reserved_leaf(
  wires,
  options : Crig::Completion::Options::ExtensionOptions,
) : Nil
  reserved = extension_reserved_leaves(wires)
  # A wire that refuses every request would leave nothing to compare against, and
  # every option would pass. Fail closed instead.
  fail "no wire encodes a request, so nothing is reserved" if reserved.empty?
  all = Set(String).new
  options.sections.each do |section, fields|
    next if fields.as_h?.try(&.empty?)

    written = Set(String).new
    extension_leaves(fields, "", written)
    all.concat(written)
    written.each do |leaf|
      clash = reserved.find do |owned|
        owned == leaf || owned.starts_with?("#{leaf}/") || leaf.starts_with?("#{owned}/")
      end
      next unless clash

      fail "#{options.provider}.#{section} writes `#{leaf}`, which `#{clash}` owns"
    end
  end
  fail "#{options.provider}'s options set no field" if all.empty?
end
