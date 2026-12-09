require "../../spec_helper"

# The span table (upstream `telemetry/equivalence_tests.rs`, #2390/#2724):
# every canonical span the builder opens — completion or modality, fresh or
# adopted, unary or streamed, and each operation's folded record — stated as
# one JSON line per case.
#
# Upstream's file compares these against the per-operation builders it replaced,
# which the port never had; the table itself is the contract, so it is pinned
# here. The target names are the port's (`crig::…`), the declared completion
# header is the pin's, and every value is what the span recorded.
private alias MatrixOperation = Crig::Telemetry::GenAiOperation
private alias MatrixBuilder = Crig::Telemetry::SpanBuilder

# The completion-parent span `completion_parent_span!` declares: the marker, the
# operation, then the fields an adopted parent must carry, in that order.
private MATRIX_PARENT_FIELDS = [
  "rig.completion_parent",
  "gen_ai.operation.name",
  "gen_ai.system_instructions",
  "gen_ai.provider.name",
  "gen_ai.request.model",
  "gen_ai.request.stream",
  "gen_ai.response.id",
  "gen_ai.response.model",
  "rig.provider_request_id",
  "gen_ai.usage.input_tokens",
  "gen_ai.usage.output_tokens",
  "gen_ai.usage.cache_read.input_tokens",
  "gen_ai.usage.cache_creation.input_tokens",
  "gen_ai.usage.tool_use_prompt_tokens",
  "gen_ai.usage.reasoning_tokens",
  "gen_ai.input.messages",
  "gen_ai.output.messages",
]

private def matrix_usage : Crig::Completion::Usage
  Crig::Completion::Usage.new(input_tokens: 10_u64, output_tokens: 0_u64, reasoning_tokens: 3_u64)
end

private def matrix_parent_span : Tracing::Span
  fields = Tracing::Field::FieldSet.new(
    MATRIX_PARENT_FIELDS.map { |name| Tracing::Field::Field.new(name) }
  )
  values = Tracing::Field::ValueSet.new(fields)
  values.record(Tracing::Field::Field.new("rig.completion_parent"), true)
  values.record(Tracing::Field::Field.new("gen_ai.operation.name"), "chat")
  Tracing::Span.new(
    Tracing::Core::Metadata.new("agent_chat", "runtime", Tracing::Level::INFO, fields: fields),
    values,
  )
end

private def matrix_descriptor : Crig::Wire::Descriptor
  Crig::Wire::Descriptor.new("prov").model("model")
end

private def matrix_call(mode : Crig::Wire::Mode = Crig::Wire::Mode::Unary) : Crig::Wire::Call
  Crig::Wire::Call.new(matrix_descriptor, mode)
end

private def matrix_reply : Crig::Wire::Reply
  Crig::Wire::Reply.new(provider: "prov")
end

private def matrix_request(
  model : String? = nil,
  preamble : String? = nil,
  content : Bool = false,
) : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    [Crig::Completion::Message.user("hi")],
    model: model,
    preamble: preamble,
    record_telemetry_content: content,
  )
end

# One case's spans, as the pin's `run` records them.
private def matrix_run(name : String, into : Array(String), &) : Nil
  capture = TraceCapture.new
  capture.use { yield }
  into << JSON.build do |json|
    json.object do
      json.field "case", name
      json.field "spans" do
        json.array { capture.spans.each { |span| span.summary.to_json(json) } }
      end
    end
  end
end

# Every case, in the order the pin runs them.
private def matrix_cases : Array(String)
  lines = [] of String
  usage = matrix_usage

  completions = [
    {"chat", MatrixOperation::Chat, nil},
    {"chat streamed", MatrixOperation::Chat, true},
    {"generate_content", MatrixOperation::GenerateContent, nil},
    {"generate_content streamed", MatrixOperation::GenerateContent, true},
    {"deprecated chat_streaming", MatrixOperation::ChatStreaming, nil},
    {"deprecated interactions", MatrixOperation::Interactions, nil},
    {"deprecated interactions_streaming", MatrixOperation::InteractionsStreaming, nil},
  ]
  completions.each do |(name, operation, streaming)|
    builder = -> do
      built = MatrixBuilder.new("prov", "model", operation)
      streaming.nil? ? built : built.streaming(streaming)
    end

    matrix_run("fresh completion #{name}", lines) { builder.call.build }
    matrix_run("fresh completion #{name} + system recorded", lines) do
      builder.call.system_instructions("sys", true).build
    end
    matrix_run("adopted completion #{name}", lines) do
      parent = matrix_parent_span
      parent.in_scope do
        builder.call.system_instructions("sys", true).build.record_token_usage(usage)
      end
    end
  end

  matrix_run("fresh completion under an ordinary ambient span is its child", lines) do
    ambient = Tracing::Span.new(Tracing::Metadata.new("ambient", "runtime", Tracing::Level::INFO))
    ambient.in_scope { MatrixBuilder.new("prov", "model", MatrixOperation::Chat).build }
  end

  matrix_run("fresh completion chat + system not recorded", lines) do
    MatrixBuilder.new("prov", "model", MatrixOperation::Chat)
      .system_instructions("sys", false)
      .build
  end

  [
    {"embeddings", MatrixOperation::Embeddings},
    {"rerank", MatrixOperation::Rerank},
    {"transcription", MatrixOperation::Transcription},
    {"image_generation", MatrixOperation::ImageGeneration},
    {"audio_generation", MatrixOperation::AudioGeneration},
  ].each do |(name, operation)|
    matrix_run("modality #{name}", lines) { MatrixBuilder.new("prov", "model", operation).build }
  end

  matrix_run("modality span under a completion parent stays fresh", lines) do
    parent = matrix_parent_span
    parent.in_scope { MatrixBuilder.new("prov", "model", MatrixOperation::Embeddings).build }
  end

  matrix_run("completion operation span+record", lines) do
    fold = Crig::Operation::Completion.new.fold(
      matrix_request(preamble: "sys", content: true),
      matrix_call,
    )
    fold.finish(
      Crig::Operation::Finish.new(usage: usage, model: "resp_model"),
      matrix_reply,
    )
  end

  matrix_run("completion operation streaming span+record_event", lines) do
    fold = Crig::Operation::Completion.new.fold(
      matrix_request(model: "override"),
      matrix_call(Crig::Wire::Mode::Streaming),
    )
    fold.finish(
      Crig::Operation::Finish.new(usage: usage, response_id: "resp_1", model: "m2"),
      matrix_reply,
    )
  end

  matrix_run("embedding operation span+record", lines) do
    fold = Crig::Operation::Embedding.new.fold(["doc"], matrix_call)
    fold.finish(
      Crig::Embeddings::EmbeddingResponse.new(
        [Crig::Embeddings::Embedding.new("", [0.5])],
        usage: usage,
        model: "emb_model",
        response_id: "emb_id",
      ),
      matrix_reply,
    )
  end

  matrix_run("rerank operation span+record", lines) do
    fold = Crig::Operation::Rerank.new.fold(Crig::Operation::RerankRequest.new("q", ["a"]), matrix_call)
    fold.finish(
      Crig::RerankResponse.new(
        [Crig::RerankResult.new(0, 0.9)],
        model: "rr_model",
        response_id: "rr_id",
        usage: usage,
      ),
      matrix_reply,
    )
  end

  matrix_run("transcription operation span+record", lines) do
    fold = Crig::Operation::Transcription.new.fold(
      Crig::TranscriptionRequest.new(Bytes[1_u8, 2_u8, 3_u8], "clip.wav"),
      matrix_call,
    )
    fold.finish(
      Crig::TranscriptionResponse.new("hello", usage: usage, response_id: "tr_id"),
      matrix_reply,
    )
  end

  matrix_run("span combinator on a native response", lines) do
    span = MatrixBuilder.new("prov", "model", MatrixOperation::Chat).build
    span.record_response("native_id", "native_model", usage)
  end

  lines
end

# One JSON line per case, in the order `matrix_cases` runs them: the pinned
# table (upstream `equivalence_tests.rs`), with the port's target names.
# One entry per case, in the order `matrix_cases` runs them: the pin's own
# table with the port's target names. `%q<>` keeps each line's JSON escapes
# literal and does not interpolate.
private MATRIX_EXPECTED = [
  %q<{"case":"fresh completion chat","spans":[{"name":"chat","target":"crig::completions","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.system_instructions","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"gen_ai.operation.name":"chat","gen_ai.provider.name":"prov","gen_ai.request.model":"model"}}]}>,
  %q<{"case":"fresh completion chat + system recorded","spans":[{"name":"chat","target":"crig::completions","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.system_instructions","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"gen_ai.operation.name":"chat","gen_ai.provider.name":"prov","gen_ai.request.model":"model","gen_ai.system_instructions":"[{\"type\":\"text\",\"content\":\"sys\"}]"}}]}>,
  %q<{"case":"adopted completion chat","spans":[{"name":"agent_chat","target":"runtime","parent":null,"fields":["rig.completion_parent","gen_ai.operation.name","gen_ai.system_instructions","gen_ai.provider.name","gen_ai.request.model","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"rig.completion_parent":true,"gen_ai.operation.name":"chat","gen_ai.provider.name":"prov","gen_ai.request.model":"model","gen_ai.system_instructions":"[{\"type\":\"text\",\"content\":\"sys\"}]","gen_ai.usage.input_tokens":10,"gen_ai.usage.output_tokens":0,"gen_ai.usage.reasoning_tokens":3}}]}>,
  %q<{"case":"fresh completion chat streamed","spans":[{"name":"chat","target":"crig::completions","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.system_instructions","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"gen_ai.operation.name":"chat","gen_ai.provider.name":"prov","gen_ai.request.model":"model","gen_ai.request.stream":true}}]}>,
  %q<{"case":"fresh completion chat streamed + system recorded","spans":[{"name":"chat","target":"crig::completions","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.system_instructions","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"gen_ai.operation.name":"chat","gen_ai.provider.name":"prov","gen_ai.request.model":"model","gen_ai.system_instructions":"[{\"type\":\"text\",\"content\":\"sys\"}]","gen_ai.request.stream":true}}]}>,
  %q<{"case":"adopted completion chat streamed","spans":[{"name":"agent_chat","target":"runtime","parent":null,"fields":["rig.completion_parent","gen_ai.operation.name","gen_ai.system_instructions","gen_ai.provider.name","gen_ai.request.model","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"rig.completion_parent":true,"gen_ai.operation.name":"chat","gen_ai.provider.name":"prov","gen_ai.request.model":"model","gen_ai.request.stream":true,"gen_ai.system_instructions":"[{\"type\":\"text\",\"content\":\"sys\"}]","gen_ai.usage.input_tokens":10,"gen_ai.usage.output_tokens":0,"gen_ai.usage.reasoning_tokens":3}}]}>,
  %q<{"case":"fresh completion generate_content","spans":[{"name":"generate_content","target":"crig::completions","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.system_instructions","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"gen_ai.operation.name":"generate_content","gen_ai.provider.name":"prov","gen_ai.request.model":"model"}}]}>,
  %q<{"case":"fresh completion generate_content + system recorded","spans":[{"name":"generate_content","target":"crig::completions","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.system_instructions","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"gen_ai.operation.name":"generate_content","gen_ai.provider.name":"prov","gen_ai.request.model":"model","gen_ai.system_instructions":"[{\"type\":\"text\",\"content\":\"sys\"}]"}}]}>,
  %q<{"case":"adopted completion generate_content","spans":[{"name":"agent_chat","target":"runtime","parent":null,"fields":["rig.completion_parent","gen_ai.operation.name","gen_ai.system_instructions","gen_ai.provider.name","gen_ai.request.model","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"rig.completion_parent":true,"gen_ai.operation.name":"generate_content","gen_ai.provider.name":"prov","gen_ai.request.model":"model","gen_ai.system_instructions":"[{\"type\":\"text\",\"content\":\"sys\"}]","gen_ai.usage.input_tokens":10,"gen_ai.usage.output_tokens":0,"gen_ai.usage.reasoning_tokens":3}}]}>,
  %q<{"case":"fresh completion generate_content streamed","spans":[{"name":"generate_content","target":"crig::completions","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.system_instructions","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"gen_ai.operation.name":"generate_content","gen_ai.provider.name":"prov","gen_ai.request.model":"model","gen_ai.request.stream":true}}]}>,
  %q<{"case":"fresh completion generate_content streamed + system recorded","spans":[{"name":"generate_content","target":"crig::completions","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.system_instructions","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"gen_ai.operation.name":"generate_content","gen_ai.provider.name":"prov","gen_ai.request.model":"model","gen_ai.system_instructions":"[{\"type\":\"text\",\"content\":\"sys\"}]","gen_ai.request.stream":true}}]}>,
  %q<{"case":"adopted completion generate_content streamed","spans":[{"name":"agent_chat","target":"runtime","parent":null,"fields":["rig.completion_parent","gen_ai.operation.name","gen_ai.system_instructions","gen_ai.provider.name","gen_ai.request.model","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"rig.completion_parent":true,"gen_ai.operation.name":"generate_content","gen_ai.provider.name":"prov","gen_ai.request.model":"model","gen_ai.request.stream":true,"gen_ai.system_instructions":"[{\"type\":\"text\",\"content\":\"sys\"}]","gen_ai.usage.input_tokens":10,"gen_ai.usage.output_tokens":0,"gen_ai.usage.reasoning_tokens":3}}]}>,
  %q<{"case":"fresh completion deprecated chat_streaming","spans":[{"name":"chat","target":"crig::completions","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.system_instructions","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"gen_ai.operation.name":"chat","gen_ai.provider.name":"prov","gen_ai.request.model":"model","gen_ai.request.stream":true}}]}>,
  %q<{"case":"fresh completion deprecated chat_streaming + system recorded","spans":[{"name":"chat","target":"crig::completions","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.system_instructions","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"gen_ai.operation.name":"chat","gen_ai.provider.name":"prov","gen_ai.request.model":"model","gen_ai.system_instructions":"[{\"type\":\"text\",\"content\":\"sys\"}]","gen_ai.request.stream":true}}]}>,
  %q<{"case":"adopted completion deprecated chat_streaming","spans":[{"name":"agent_chat","target":"runtime","parent":null,"fields":["rig.completion_parent","gen_ai.operation.name","gen_ai.system_instructions","gen_ai.provider.name","gen_ai.request.model","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"rig.completion_parent":true,"gen_ai.operation.name":"chat","gen_ai.provider.name":"prov","gen_ai.request.model":"model","gen_ai.request.stream":true,"gen_ai.system_instructions":"[{\"type\":\"text\",\"content\":\"sys\"}]","gen_ai.usage.input_tokens":10,"gen_ai.usage.output_tokens":0,"gen_ai.usage.reasoning_tokens":3}}]}>,
  %q<{"case":"fresh completion deprecated interactions","spans":[{"name":"chat","target":"crig::completions","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.system_instructions","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"gen_ai.operation.name":"chat","gen_ai.provider.name":"prov","gen_ai.request.model":"model"}}]}>,
  %q<{"case":"fresh completion deprecated interactions + system recorded","spans":[{"name":"chat","target":"crig::completions","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.system_instructions","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"gen_ai.operation.name":"chat","gen_ai.provider.name":"prov","gen_ai.request.model":"model","gen_ai.system_instructions":"[{\"type\":\"text\",\"content\":\"sys\"}]"}}]}>,
  %q<{"case":"adopted completion deprecated interactions","spans":[{"name":"agent_chat","target":"runtime","parent":null,"fields":["rig.completion_parent","gen_ai.operation.name","gen_ai.system_instructions","gen_ai.provider.name","gen_ai.request.model","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"rig.completion_parent":true,"gen_ai.operation.name":"chat","gen_ai.provider.name":"prov","gen_ai.request.model":"model","gen_ai.system_instructions":"[{\"type\":\"text\",\"content\":\"sys\"}]","gen_ai.usage.input_tokens":10,"gen_ai.usage.output_tokens":0,"gen_ai.usage.reasoning_tokens":3}}]}>,
  %q<{"case":"fresh completion deprecated interactions_streaming","spans":[{"name":"chat","target":"crig::completions","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.system_instructions","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"gen_ai.operation.name":"chat","gen_ai.provider.name":"prov","gen_ai.request.model":"model","gen_ai.request.stream":true}}]}>,
  %q<{"case":"fresh completion deprecated interactions_streaming + system recorded","spans":[{"name":"chat","target":"crig::completions","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.system_instructions","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"gen_ai.operation.name":"chat","gen_ai.provider.name":"prov","gen_ai.request.model":"model","gen_ai.system_instructions":"[{\"type\":\"text\",\"content\":\"sys\"}]","gen_ai.request.stream":true}}]}>,
  %q<{"case":"adopted completion deprecated interactions_streaming","spans":[{"name":"agent_chat","target":"runtime","parent":null,"fields":["rig.completion_parent","gen_ai.operation.name","gen_ai.system_instructions","gen_ai.provider.name","gen_ai.request.model","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"rig.completion_parent":true,"gen_ai.operation.name":"chat","gen_ai.provider.name":"prov","gen_ai.request.model":"model","gen_ai.request.stream":true,"gen_ai.system_instructions":"[{\"type\":\"text\",\"content\":\"sys\"}]","gen_ai.usage.input_tokens":10,"gen_ai.usage.output_tokens":0,"gen_ai.usage.reasoning_tokens":3}}]}>,
  %q<{"case":"fresh completion under an ordinary ambient span is its child","spans":[{"name":"ambient","target":"runtime","parent":null,"fields":[],"values":{}},{"name":"chat","target":"crig::completions","parent":"ambient","fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.system_instructions","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"gen_ai.operation.name":"chat","gen_ai.provider.name":"prov","gen_ai.request.model":"model"}}]}>,
  %q<{"case":"fresh completion chat + system not recorded","spans":[{"name":"chat","target":"crig::completions","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.system_instructions","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"gen_ai.operation.name":"chat","gen_ai.provider.name":"prov","gen_ai.request.model":"model"}}]}>,
  %q<{"case":"modality embeddings","spans":[{"name":"embeddings","target":"crig::modalities","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens"],"values":{"gen_ai.operation.name":"embeddings","gen_ai.provider.name":"prov","gen_ai.request.model":"model"}}]}>,
  %q<{"case":"modality rerank","spans":[{"name":"rerank","target":"crig::modalities","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens"],"values":{"gen_ai.operation.name":"rerank","gen_ai.provider.name":"prov","gen_ai.request.model":"model"}}]}>,
  %q<{"case":"modality transcription","spans":[{"name":"transcription","target":"crig::modalities","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens"],"values":{"gen_ai.operation.name":"transcription","gen_ai.provider.name":"prov","gen_ai.request.model":"model"}}]}>,
  %q<{"case":"modality image_generation","spans":[{"name":"image_generation","target":"crig::modalities","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens"],"values":{"gen_ai.operation.name":"image_generation","gen_ai.provider.name":"prov","gen_ai.request.model":"model"}}]}>,
  %q<{"case":"modality audio_generation","spans":[{"name":"audio_generation","target":"crig::modalities","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens"],"values":{"gen_ai.operation.name":"audio_generation","gen_ai.provider.name":"prov","gen_ai.request.model":"model"}}]}>,
  %q<{"case":"modality span under a completion parent stays fresh","spans":[{"name":"agent_chat","target":"runtime","parent":null,"fields":["rig.completion_parent","gen_ai.operation.name","gen_ai.system_instructions","gen_ai.provider.name","gen_ai.request.model","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"rig.completion_parent":true,"gen_ai.operation.name":"chat"}},{"name":"embeddings","target":"crig::modalities","parent":"agent_chat","fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens"],"values":{"gen_ai.operation.name":"embeddings","gen_ai.provider.name":"prov","gen_ai.request.model":"model"}}]}>,
  %q<{"case":"completion operation span+record","spans":[{"name":"chat","target":"crig::completions","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.system_instructions","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"gen_ai.operation.name":"chat","gen_ai.provider.name":"prov","gen_ai.request.model":"model","gen_ai.system_instructions":"[{\"type\":\"text\",\"content\":\"sys\"}]","gen_ai.request.stream":false,"gen_ai.response.model":"resp_model","gen_ai.usage.input_tokens":10,"gen_ai.usage.output_tokens":0,"gen_ai.usage.reasoning_tokens":3}}]}>,
  %q<{"case":"completion operation streaming span+record_event","spans":[{"name":"chat","target":"crig::completions","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.system_instructions","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"gen_ai.operation.name":"chat","gen_ai.provider.name":"prov","gen_ai.request.model":"override","gen_ai.request.stream":true,"gen_ai.response.id":"resp_1","gen_ai.response.model":"m2","gen_ai.usage.input_tokens":10,"gen_ai.usage.output_tokens":0,"gen_ai.usage.reasoning_tokens":3}}]}>,
  %q<{"case":"embedding operation span+record","spans":[{"name":"embeddings","target":"crig::modalities","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens"],"values":{"gen_ai.operation.name":"embeddings","gen_ai.provider.name":"prov","gen_ai.request.model":"model","gen_ai.response.id":"emb_id","gen_ai.response.model":"emb_model","gen_ai.usage.input_tokens":10,"gen_ai.usage.output_tokens":0,"gen_ai.usage.reasoning_tokens":3}}]}>,
  %q<{"case":"rerank operation span+record","spans":[{"name":"rerank","target":"crig::modalities","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens"],"values":{"gen_ai.operation.name":"rerank","gen_ai.provider.name":"prov","gen_ai.request.model":"model","gen_ai.response.id":"rr_id","gen_ai.response.model":"rr_model","gen_ai.usage.input_tokens":10,"gen_ai.usage.output_tokens":0,"gen_ai.usage.reasoning_tokens":3}}]}>,
  %q<{"case":"transcription operation span+record","spans":[{"name":"transcription","target":"crig::modalities","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens"],"values":{"gen_ai.operation.name":"transcription","gen_ai.provider.name":"prov","gen_ai.request.model":"model","gen_ai.response.id":"tr_id","gen_ai.usage.input_tokens":10,"gen_ai.usage.output_tokens":0,"gen_ai.usage.reasoning_tokens":3}}]}>,
  %q<{"case":"span combinator on a native response","spans":[{"name":"chat","target":"crig::completions","parent":null,"fields":["gen_ai.operation.name","gen_ai.provider.name","gen_ai.request.model","gen_ai.system_instructions","gen_ai.request.stream","gen_ai.response.id","gen_ai.response.model","rig.provider_request_id","gen_ai.usage.input_tokens","gen_ai.usage.output_tokens","gen_ai.usage.cache_read.input_tokens","gen_ai.usage.cache_creation.input_tokens","gen_ai.usage.tool_use_prompt_tokens","gen_ai.usage.reasoning_tokens","gen_ai.input.messages","gen_ai.output.messages"],"values":{"gen_ai.operation.name":"chat","gen_ai.provider.name":"prov","gen_ai.request.model":"model","gen_ai.response.id":"native_id","gen_ai.response.model":"native_model","gen_ai.usage.input_tokens":10,"gen_ai.usage.output_tokens":0,"gen_ai.usage.reasoning_tokens":3}}]}>,
]

describe "the canonical span table" do
  it "matches the pinned table, case by case" do
    expected = MATRIX_EXPECTED
    actual = matrix_cases
    actual.size.should eq(expected.size)

    # The table is the contract: a span's name, target, parent, declared fields
    # and every value it recorded, for every case the pin states.
    actual.each_with_index do |line, index|
      line.should eq(expected[index])
    end
  end

  # The capture the table reads through (upstream `TraceCapture`): a span's
  # values, its later records, the warnings a run emitted, and the reset.
  it "keeps a span's values, its records and the warnings it saw" do
    capture = TraceCapture.new
    capture.use do
      span = Tracing::Span.new(
        Tracing::Metadata.new("work", "harness", Tracing::Level::INFO),
      )
      span.record_field("answer", 42_u64)
      span.record_field("answer", 43_u64)
      span.record_field("note", "kept")
      Tracing.warn("a warning", detail: "named")
    end

    span = capture.last_span.not_nil!
    span.u64("answer").should eq(43_u64)
    span.record_count("answer").should eq(2)
    span.recorded_texts("answer").should eq(["42", "43"])
    span.text("note").should eq("kept")
    capture.values_of("answer").should eq([42_u64, 43_u64].map { |value| JSON::Any.new(value) })
    capture.warnings.should eq(["a warning detail=named"])

    capture.clear
    capture.spans.should be_empty
    capture.events.should be_empty
  end
end
