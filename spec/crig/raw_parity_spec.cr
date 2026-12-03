require "../spec_helper"

# Guarantee 5 over every recorded pair: one prompt answered unary and streamed,
# on one API, rebuilds the same document, so a streamed reply's `raw` is the
# unary document of the same turn (upstream `test_utils/raw_parity.rs`).
#
# Each pair names an interaction under a provider's recordings (`file` or
# `file#n`) and the JSON pointers to what the two answers of the prompt cannot
# share (generated text, signatures, counts), which parity drops before
# comparing.
private record RawPair,
  provider : String,
  unary : String,
  streamed : String,
  minted : Array(String)

# The recorded pairs whose wire this port does not serve yet, with the phase
# that lands it — kept apart so the table above stays every pair the corpus
# records and the day one of these becomes runnable fails here instead of
# passing unnoticed.
private record RegisteredPair,
  provider : String,
  unary : String,
  streamed : String,
  phase : String

private REGISTERED_PAIRS = [
  # Copilot's completion wire.
  RegisteredPair.new("copilot", "reasoning_roundtrip/nonstreaming",
    "reasoning_roundtrip/streaming", "Phase 8"),
]

private RAW_PAIRS = [
  RawPair.new("ollama", "raw_capture_matrix/raw_exposes_envelope_fields", "raw_stream_capture_matrix/stream_terminal_reproduces_the_usage_chunk", ["/choices/0/message/content", "/choices/0/message/reasoning", "/usage"]),
  RawPair.new("ollama", "history_survival_matrix/unary", "history_survival_matrix/streaming", ["/choices/0/message/content", "/choices/0/message/reasoning", "/choices/0/message/tool_calls/0/index", "/choices/0/message/tool_calls/1/index", "/usage"]),
  RawPair.new("ollama", "reasoning_roundtrip/nonstreaming", "reasoning_roundtrip/streaming", ["/choices/0/message/content", "/choices/0/message/reasoning", "/usage"]),
  RawPair.new("cohere", "raw_capture_matrix/raw_exposes_envelope_fields", "raw_stream_capture_matrix/stream_terminal_reproduces_the_usage_chunk", ["/choices/0/message/content", "/usage"]),
  RawPair.new("anthropic", "raw_capture_matrix/raw_exposes_stop_sequence", "raw_stream_capture_matrix/raw_exposes_stop_sequence", [] of String),
  RawPair.new("anthropic", "raw_capture_matrix/raw_exposes_thinking_block_and_signature", "raw_stream_capture_matrix/terminal_raw_round_trips_for_thinking_stream", ["/content/0/signature"]),
  RawPair.new("anthropic", "raw_capture_matrix/raw_exposes_tool_use_block", "raw_stream_capture_matrix/terminal_raw_round_trips_for_tool_use_stream", [] of String),
  RawPair.new("anthropic", "raw_capture_matrix/raw_round_trips_into_provider_type", "raw_stream_capture_matrix/terminal_raw_round_trips_into_provider_type", ["/content/0/text", "/usage"]),
  RawPair.new("anthropic", "raw_capture_matrix/normalized_fields_match_raw_renormalized", "raw_stream_capture_matrix/normalized_terminal_matches_raw_renormalized", ["/content/0/text", "/usage"]),
  RawPair.new("gemini", "raw_capture_matrix/raw_exposes_forced_function_call", "raw_stream_capture_matrix/raw_terminal_keeps_stop_on_forced_function_call", ["/responseId"]),
  RawPair.new("gemini", "generate_tool_args/nested_arguments_roundtrip_nonstreaming", "generate_tool_args/nested_arguments_streaming", ["/responseId", "/candidates/0/content/parts/0/thoughtSignature"]),
  RawPair.new("gemini", "corpus_breadth/output_tool_unary", "corpus_breadth/output_tool_streamed", ["/responseId", "/candidates/0/content/parts/0/thoughtSignature"]),
  RawPair.new("gemini", "corpus_matrix/causal_completion_concurrent", "corpus_matrix/causal_completion_streamed", ["/responseId", "/candidates/0/content/parts/0/thoughtSignature", "/candidates/0/finishMessage"]),
  RawPair.new("gemini", "regression/structured_output_without_max_tokens", "regression/streaming_structured_output_without_max_tokens", ["/responseId", "/candidates/0/content/parts/0/text", "/candidates/0/content/parts/0/thoughtSignature", "/usageMetadata"]),
  RawPair.new("gemini", "auto_caching/support_chat_100_current_turn", "auto_caching/support_chat_100_streamed", ["/responseId", "/candidates/0/content/parts/0/thoughtSignature", "/candidates/0/finishMessage", "/usageMetadata"]),
  RawPair.new("ollama", "native/inline_think_whole", "native/inline_think_streamed", ["/total_duration", "/load_duration", "/prompt_eval_duration", "/eval_duration", "/prompt_eval_cached_count"]),
  RawPair.new("openai", "raw_capture_matrix/chat_raw_round_trips_typed", "raw_stream_capture_matrix/chat_stream_raw_round_trips_typed", [] of String),
  RawPair.new("openai", "raw_capture_matrix/chat_tool_call_raw_round_trips_typed", "raw_stream_capture_matrix/chat_tool_call_stream_raw_round_trips_typed", [] of String),
  RawPair.new("openai", "raw_capture_matrix/responses_raw_exposes_service_tier_and_store", "raw_stream_capture_matrix/responses_stream_raw_exposes_status", ["/billing"]),
  RawPair.new("openrouter", "raw_capture_matrix/raw_round_trips_openrouter_type", "raw_stream_capture_matrix/stream_raw_exposes_terminal_cost_and_provider", [] of String),
  RawPair.new("perplexity", "raw_capture_matrix/normalized_fields_match_raw_renormalized", "raw_stream_capture_matrix/stream_raw_exposes_terminal_usage_and_object", [] of String),
  RawPair.new("deepseek", "followup_hunt_matrix/blocking_stop_sequence_reaches_the_wire_and_stops_generation", "followup_hunt_matrix/streaming_stop_sequence_reaches_the_wire_and_stops_generation", [] of String),
  RawPair.new("deepseek", "streaming_logprobs_matrix/blocking_disabled_length_top_absent", "streaming_logprobs_matrix/streaming_disabled_length_top_absent", ["/choices/0/logprobs/content/0/logprob"]),
  RawPair.new("deepseek", "streaming_logprobs_matrix/blocking_low_length_top_absent", "streaming_logprobs_matrix/streaming_low_length_top_absent", ["/choices/0/logprobs/reasoning_content/0/logprob"]),
  RawPair.new("deepseek", "streaming_logprobs_matrix/blocking_low_length_top_two", "streaming_logprobs_matrix/streaming_low_length_top_two", ["/choices/0/logprobs/reasoning_content/0/logprob", "/choices/0/logprobs/reasoning_content/0/top_logprobs/0/logprob", "/choices/0/logprobs/reasoning_content/0/top_logprobs/1/logprob"]),
  RawPair.new("deepseek", "turn_termination_matrix/blocking_truncated_turn_reports_length_and_cap", "turn_termination_matrix/streaming_truncated_turn_reports_length_and_cap", [] of String),
  RawPair.new("doubleword", "finish_reason_matrix/blocking_natural_stop", "finish_reason_matrix/streaming_natural_stop", [] of String),
  RawPair.new("doubleword", "finish_reason_matrix/blocking_tool_calls", "finish_reason_matrix/streaming_tool_calls", ["/choices/0/message/reasoning_content", "/choices/0/message/reasoning_details", "/choices/0/message/tool_calls/0/function/arguments", "/usage"]),
  RawPair.new("llamacpp", "response_shape_matrix/two_candidates_blocking", "response_shape_matrix/two_candidates_streaming", ["/choices/0/message/content", "/timings", "/usage"]),
  RawPair.new("llamacpp", "truncation_matrix/tool_call_cut_mid_arguments", "truncation_matrix/streaming_tool_call_cut_mid_arguments", ["/choices/0/message/content", "/timings"]),
  RawPair.new("openai", "chat_streaming_logprobs_matrix/blocking_gpt_4_1_mini_length_top_zero", "chat_streaming_logprobs_matrix/streaming_gpt_4_1_mini_length_top_zero", [] of String),
  RawPair.new("openai", "chat_streaming_logprobs_matrix/blocking_gpt_4_1_mini_stop_top_absent", "chat_streaming_logprobs_matrix/streaming_gpt_4_1_mini_stop_top_absent", [] of String),
  RawPair.new("openai", "chat_terminal_metadata_matrix/blocking_gpt_4o_mini_tiny_plain_two", "chat_terminal_metadata_matrix/streaming_gpt_4o_mini_tiny_plain_two", [] of String),
  RawPair.new("openrouter", "reasoning_tool_order_matrix/blocking_single", "reasoning_tool_order_matrix/streaming_single", ["/choices/0/message/reasoning", "/choices/0/message/reasoning_details/0/text", "/choices/0/message/reasoning_details/0/signature", "/choices/0/message/tool_calls/0/index", "/usage"]),
  RawPair.new("openrouter", "refusal_matrix/blocking_refusal_with_tools_in_request", "refusal_matrix/streaming_refusal_emits_no_tool_calls", [] of String),
  RawPair.new("openrouter", "streaming_logprobs_matrix/blocking_gpt_4_1_mini_stop_top_absent", "streaming_logprobs_matrix/streaming_gpt_4_1_mini_stop_top_absent", [] of String),
  RawPair.new("openrouter", "terminal_metadata_matrix/blocking_gpt_4_1_mini_tiny_plain_two", "terminal_metadata_matrix/streaming_gpt_4_1_mini_tiny_plain_two", [] of String),
  RawPair.new("openrouter", "terminal_metadata_matrix/blocking_gpt_4_1_mini_tiny_tool", "terminal_metadata_matrix/streaming_gpt_4_1_mini_tiny_tool", ["/choices/0/message/tool_calls/0/index"]),
  RawPair.new("openrouter", "terminal_metadata_matrix/blocking_gpt_4o_mini_tiny_plain_one", "terminal_metadata_matrix/streaming_gpt_4o_mini_tiny_plain_one", [] of String),
  RawPair.new("venice", "turn_termination_matrix/blocking_truncated_turn_reports_length_and_cap", "turn_termination_matrix/streaming_truncated_turn_reports_length_and_cap", ["/choices/0/message/content", "/choices/0/message/reasoning_encrypted", "/venice_parameters"]),
  RawPair.new("groq", "history_survival_matrix/unary", "history_survival_matrix/streaming", ["/choices/0/message/channel", "/choices/0/message/reasoning", "/system_fingerprint", "/usage", "/x_groq/seed", "/x_groq/usage"]),
  RawPair.new("groq", "agent_tool_sessions/parallel_tool_calls_single_turn_nonstreaming", "agent_tool_sessions/parallel_tool_calls_single_turn_streaming", ["/usage/completion_time", "/usage/prompt_time", "/usage/queue_time", "/usage/total_time", "/x_groq/seed", "/x_groq/usage"]),
  RawPair.new("mistral", "history_survival_matrix/unary", "history_survival_matrix/streaming", ["/choices/0/message/content", "/choices/0/message/tool_calls/0/index", "/choices/0/message/tool_calls/1/index", "/usage/prompt_tokens_details/cached_tokens"]),
  RawPair.new("openai", "long_task_matrix/chat_repair", "long_task_matrix/chat_repair_streamed", [] of String),
  RawPair.new("openrouter", "reasoning_roundtrip/nonstreaming", "reasoning_roundtrip/streaming", ["/choices/0/message/content", "/choices/0/message/reasoning", "/choices/0/message/reasoning_details/0/summary", "/choices/0/message/reasoning_details/1/data", "/usage"]),
  RawPair.new("openrouter", "agent_tool_sessions/sequential_complex_tool_calls_nonstreaming", "agent_tool_sessions/sequential_complex_tool_calls_streaming", ["/choices/0/message/tool_calls/0/index"]),
  RawPair.new("venice", "reasoning_matrix/tool_unary", "reasoning_matrix/tool_streamed", ["/choices/0/message/content", "/choices/0/message/reasoning_content", "/cost", "/usage", "/venice_parameters"]),
  RawPair.new("doubleword", "history_survival_matrix/unary", "history_survival_matrix/streaming", ["/service_tier", "/usage"]),
  RawPair.new("anthropic", "corpus_host/custom_at_completion_call", "corpus_host/custom_at_start_streamed", ["/content/0/text", "/usage"]),
  RawPair.new("anthropic", "corpus_memory/two_runs#2", "corpus_memory/two_runs_streamed#2", [] of String),
  RawPair.new("anthropic", "corpus_output/prompted_unary", "corpus_output/prompted_streamed", [] of String),
  RawPair.new("anthropic", "corpus_request_shape/output_schema_unary", "corpus_request_shape/output_schema_streamed", [] of String),
  RawPair.new("anthropic", "corpus_request_shape/thinking_unary", "corpus_request_shape/thinking_streamed", ["/content/0/signature"]),
  RawPair.new("anthropic", "corpus_request_shape/tool_choice_auto", "corpus_endings/tool_dispatch_cancelled_streamed", [] of String),
  RawPair.new("anthropic", "corpus_shaping/extra_context", "corpus_shaping/extra_context_streamed", [] of String),
  RawPair.new("anthropic", "models/sonnet_5_5/session#20", "models/sonnet_5_5/session#21", [] of String),
  RawPair.new("anthropic", "request_override/request_overridden_by_hook_blocking", "request_override/request_overridden_by_hook_streaming", [] of String),
  RawPair.new("gemini", "agent_run_recovery/repair_renames_tool_call_and_executes_it", "agent_run_streamed/streamed_repair_continues_the_same_stream", ["/candidates/0/content/parts/0/thoughtSignature", "/responseId", "/usageMetadata"]),
  RawPair.new("gemini", "agent_run_recovery/repair_renames_tool_call_and_executes_it#2", "agent_run_streamed/streamed_repair_continues_the_same_stream#2", ["/responseId"]),
  RawPair.new("gemini", "agent_run_recovery/repair_to_disallowed_name_fails_with_unknown_tool_call", "agent_run_streamed/builtin_streaming_cancellation_history_includes_assistant_turn", ["/candidates/0/content/parts/0/thoughtSignature", "/responseId"]),
  RawPair.new("gemini", "auto_caching/support_chat_100_compaction", "auto_caching/support_chat_100_streamed", ["/candidates/0/content/parts/0/thoughtSignature", "/candidates/0/finishMessage", "/responseId", "/usageMetadata"]),
  RawPair.new("groq", "agent_tool_sessions/sequential_complex_tool_calls_nonstreaming", "agent_tool_sessions/sequential_complex_tool_calls_streaming", ["/usage", "/x_groq/seed", "/x_groq/usage"]),
  RawPair.new("mistral", "prompt_caching/blocking_probe", "prompt_caching/streaming_probe", [] of String),
  RawPair.new("mistral", "prompt_caching/blocking_probe#3", "prompt_caching/streaming_probe#3", ["/usage"]),
  RawPair.new("openai", "models/gpt_5_4_nano/session#58", "models/gpt_5_4_nano/session#59", [] of String),
  RawPair.new("openai", "models/gpt_5_4_nano/session#84", "models/gpt_5_4_nano/session#86", [] of String),
  RawPair.new("openai", "models/gpt_6_luna/session#58", "models/gpt_6_luna/session#59", [] of String),
  RawPair.new("openai", "models/gpt_6_luna/session#84", "models/gpt_6_luna/session#86", [] of String),
  RawPair.new("openai", "refusal_matrix/cross_surface_refusal_parity#2", "refusal_matrix/chat_streaming_agent_surfaces_refusal", ["/choices/0/message/refusal", "/usage"]),
  RawPair.new("openai", "corpus_host/embed_prompt#2", "corpus_host/embed_prompt_streamed#2", ["/billing"]),
  RawPair.new("openai", "corpus_output/prompted_unary", "corpus_breadth/prompted_streamed", ["/billing", "/output/0/content/0/text", "/usage"]),
  RawPair.new("openai", "corpus_output/tool_unary", "corpus_breadth/output_tool_streamed", ["/billing", "/output/0/arguments", "/output/0/call_id", "/usage"]),
  RawPair.new("openai", "corpus_retrieval/dynamic_context_one#3", "corpus_retrieval/dynamic_context_one_streamed#3", ["/billing"]),
  RawPair.new("openai", "corpus_retrieval/retrieved_tools_one#3", "corpus_retrieval/retrieved_tools_one_streamed#3", ["/billing", "/output/0/call_id"]),
  RawPair.new("openai", "models/gpt_5_2_pro/session#16", "models/gpt_5_2_pro/session#17", ["/billing", "/output/0/encrypted_content"]),
  RawPair.new("openai", "models/gpt_5_2_pro/session#42", "models/gpt_5_2_pro/session#44", ["/billing", "/output/0/encrypted_content", "/output/1/call_id", "/usage"]),
  RawPair.new("openai", "models/gpt_5_4_nano/session#16", "models/gpt_5_4_nano/session#17", ["/billing"]),
  RawPair.new("openai", "models/gpt_5_4_nano/session#42", "models/gpt_5_4_nano/session#44", ["/billing", "/output/0/arguments", "/output/0/call_id", "/usage"]),
  RawPair.new("openai", "models/gpt_6_luna/session#16", "models/gpt_6_luna/session#17", ["/billing"]),
  RawPair.new("openai", "models/gpt_6_luna/session#42", "models/gpt_6_luna/session#44", ["/billing", "/output/0/call_id"]),
  RawPair.new("openai", "raw_capture_agent_matrix/responses_blocking_hooks_see_raw", "raw_capture_agent_matrix/responses_streamed_hooks_see_raw", ["/billing"]),
  RawPair.new("openai", "refusal_matrix/cross_surface_refusal_parity", "refusal_matrix/responses_agent_streaming_refusal_surfaces", ["/billing", "/output/0/content/0/refusal", "/usage"]),
  RawPair.new("openai", "response_metadata_matrix/object_top_p_blocking_tool_call", "response_metadata_matrix/object_top_p_streaming_terminal_usage", ["/billing"]),
  RawPair.new("openai", "web_search_citations/streamed_and_unary#2", "web_search_citations/streamed_and_unary", ["/billing", "/output/0/encrypted_content", "/output/1/action", "/output/2/encrypted_content", "/output/3/content/0/annotations/0/end_index", "/output/3/content/0/annotations/0/start_index", "/output/3/content/0/annotations/0/title", "/output/3/content/0/annotations/0/url", "/output/3/content/0/text", "/usage"]),
  RawPair.new("openrouter", "prompt_caching/blocking_probe", "prompt_caching/streaming_probe", ["/usage"]),
  RawPair.new("openrouter", "prompt_caching/blocking_probe#3", "prompt_caching/streaming_probe#3", [] of String),
  RawPair.new("openrouter", "reasoning_usage_matrix/transports_agree_on_reasoning_tokens", "reasoning_usage_matrix/transports_agree_on_reasoning_tokens#2", ["/choices/0/message/content", "/choices/0/message/reasoning", "/choices/0/message/reasoning_details/0/summary", "/choices/0/message/reasoning_details/1/data", "/usage"]),
  RawPair.new("openrouter", "refusal_matrix/transports_agree_on_the_refusal_text", "refusal_matrix/transports_agree_on_the_refusal_text#2", ["/choices/0/message/refusal", "/usage"]),
  RawPair.new("openrouter", "upstream_switch_matrix/switch_unary", "upstream_switch_matrix/switch_streamed", ["/choices/0/message/content", "/choices/0/message/reasoning", "/choices/0/message/reasoning_details/0/signature", "/choices/0/message/reasoning_details/0/text", "/choices/0/message/tool_calls/0/index", "/usage"]),
  RawPair.new("openrouter", "upstream_switch_matrix/responses_switch_unary", "upstream_switch_matrix/responses_switch_streamed", ["/output/0/content/0/text", "/output/0/signature", "/output/1/content/0/text", "/output/2/call_id", "/usage"]),
  RawPair.new("perplexity", "prompt_caching/blocking_probe", "prompt_caching/streaming_probe", [] of String),
  RawPair.new("perplexity", "prompt_caching/blocking_probe#3", "prompt_caching/streaming_probe#3", [] of String),
  RawPair.new("venice", "history_survival_matrix/unary", "history_survival_matrix/streaming", ["/choices/0/message/content", "/venice_parameters"]),
  RawPair.new("xai", "permission_control/permission_control_prompt_example", "permission_control/permission_control_streaming_example", ["/output/0/encrypted_content", "/output/0/summary/0/text", "/output/1/call_id", "/output/2/call_id", "/reasoning", "/temperature", "/top_p", "/usage"]),
  RawPair.new("xai", "prompt_caching/blocking_probe", "prompt_caching/streaming_probe", ["/output/0/encrypted_content", "/reasoning", "/top_p", "/usage"]),
  RawPair.new("xai", "web_search_citations/streamed_and_unary#2", "web_search_citations/streamed_and_unary", ["/output/0/encrypted_content", "/output/1/action/query", "/output/1/action/sources", "/output/2/action/query", "/output/2/action/sources", "/output/3/encrypted_content", "/output/4/encrypted_content", "/output/5/encrypted_content", "/output/6/content/0/annotations/0/end_index", "/output/6/content/0/annotations/0/start_index", "/output/6/content/0/text", "/reasoning", "/temperature", "/tools/0/search_context_size", "/top_p", "/usage"]),
]

# The dialect `provider` recorded on (upstream `raw_parity/tests.rs::dialect`).
private def raw_pair_dialect(provider : String) : Crig::Providers::OpenAI::Wire::Dialect
  case provider
  when "cohere"     then Crig::Providers::OpenAI::Wire::Dialects::COHERE
  when "openai"     then Crig::Providers::OpenAI::Wire::Dialects::OPENAI
  when "openrouter" then Crig::Providers::OpenAI::Wire::Dialects::OPENROUTER
  when "perplexity" then Crig::Providers::OpenAI::Wire::Dialects::PERPLEXITY
  when "deepseek"   then Crig::Providers::OpenAI::Wire::Dialects::DEEPSEEK
  when "doubleword" then Crig::Providers::OpenAI::Wire::Dialects::DOUBLEWORD
  when "llamacpp"   then Crig::Providers::OpenAI::Wire::Dialects::LLAMACPP
  when "groq"       then Crig::Providers::OpenAI::Wire::Dialects::GROQ
  when "mistral"    then Crig::Providers::OpenAI::Wire::Dialects::MISTRAL
  when "venice"     then Crig::Providers::OpenAI::Wire::Dialects::VENICE
  when "xai"        then Crig::Providers::OpenAI::Wire::Dialects::XAI
  else                   raise "no wire for #{provider}"
  end
end

# Parity of one recorded pair on the wire its unary recording was answered on:
# the endpoint decides the route, the body the model. Each branch names one wire
# type, which the driver requires.
private def assert_pair_parity(pair : RawPair) : Nil
  unary = "#{pair.provider}/#{pair.unary}"
  streamed = "#{pair.provider}/#{pair.streamed}"
  recorded = RawParity.recorded_interaction(unary)
  model = Crig::JSONUtils.parse_tool_arguments(recorded.request.body || "{}")["model"]?.try(&.as_s?) || "model"
  case pair.provider
  when "anthropic"
    RawParity.assert_parity(
      Crig::Providers::Anthropic::AnthropicConfig.new("test-key").completion(model),
      unary, streamed, pair.minted,
    )
  when "gemini"
    RawParity.assert_parity(
      Crig::Providers::Gemini::GeminiConfig.new("test-key").completion("gemini-2.5-flash-lite"),
      unary, streamed, pair.minted,
    )
  when "ollama"
    config = Crig::Providers::Ollama::OllamaConfig.new
    if recorded.request.path == "/api/chat"
      RawParity.assert_parity(config.native_completion(model), unary, streamed, pair.minted)
    else
      RawParity.assert_parity(config.completion(model), unary, streamed, pair.minted)
    end
  else
    config = Crig::Providers::OpenAI::OpenAIConfig.with_key(raw_pair_dialect(pair.provider), "test-key")
    if recorded.request.path.ends_with?("/responses")
      RawParity.assert_parity(config.responses(model), unary, streamed, pair.minted)
    else
      RawParity.assert_parity(config.chat(model), unary, streamed, pair.minted)
    end
  end
end

# Pairs another crate's test checks (upstream `CHECKED_ELSEWHERE`): the port has
# no bedrock crate yet, so the pair is registered with the phase that lands it.
private CHECKED_ELSEWHERE = [
  {"bedrock", "tool_choice/specific_add_raw_nonstreaming", "tool_choice/specific_add_raw_streaming"},
]

# Every interaction the corpus records, grouped by the turn it answers: the
# provider, the endpoint without its streaming suffix, and the body without its
# streaming switches (keys sorted). Each group holds the names that answered it
# unary and streamed.
private def raw_pair_turns : Hash({String, String, String}, {Set(String), Set(String)})
  turns = Hash({String, String, String}, {Set(String), Set(String)}).new
  root = Path[Crig::Cassette.cassettes_dir]
  Dir.glob(File.join(root.to_s, "**", "*.yaml")).sort.each do |path|
    relative = Path[path].relative_to(root)
    provider = relative.parts.first
    recording =
      begin
        Crig::Cassette::Recording.load(path)
      rescue Crig::Cassette::ParseError
        next
      end
    prefix = relative.to_s.lchop("#{provider}/").chomp(".yaml")
    recording.interactions.each_with_index do |recorded, position|
      next unless recorded.response.status == 200

      body =
        begin
          JSON.parse(recorded.request.body || "{}")
        rescue JSON::ParseException
          next
        end
      fields = body.as_h? || next
      fields.delete("stream")
      fields.delete("stream_options")
      key = {provider, RawParity.turn_endpoint(recorded.request.path), RawParity.canonical(body)}
      unary, streamed = turns[key] ||= {Set(String).new, Set(String).new}
      name = "#{prefix}##{position + 1}"
      if RawParity.streamed?(recorded.response)
        streamed << name
      else
        unary << name
      end
    end
  end
  turns
end

describe "raw parity over the recorded pairs" do
  it "compares a document as the unary body states it" do
    document = JSON.parse(<<-JSON)
      {"id":"a","created":1,"object":"chat.completion",
       "choices":[{"message":{"content":"pong","annotations":[],"refusal":null}}],
       "usage":{"total_tokens":3},"extra":{}}
      JSON

    RawParity.comparable(document, ["/usage"]).should eq(JSON.parse(<<-JSON))
      {"object":"chat.completion","choices":[{"message":{"content":"pong"}}]}
      JSON
  end

  it "keeps the pairs whose wire the port does not serve yet registered" do
    REGISTERED_PAIRS.size.should eq(1)
    runnable = RAW_PAIRS.map { |pair| "#{pair.provider}/#{pair.unary}" }
    REGISTERED_PAIRS.each do |registered|
      runnable.should_not contain("#{registered.provider}/#{registered.unary}")
      registered.phase.should match(/^Phase \d+$/)
    end
  end

  RAW_PAIRS.each do |pair|
    it "agrees whole on #{pair.provider}/#{pair.unary}" do
      assert_pair_parity(pair)
    end
  end

  # Interactions has no recorded pair: the recorded unary interaction against the
  # stream the same turn sends, in the event grammar
  # `gemini/corpus_delta/interactions_baseline` records, whose
  # `interaction.completed` is the resource without its steps.
  it "rebuilds the recorded unary interaction from its stream" do
    recorded = RawParity.recorded_reply("gemini/interactions_raw_capture_matrix/raw_roundtrips_interaction")
    unary = JSON.parse(recorded.body)
    resource = JSON.parse(recorded.body)
    resource.as_h.delete("steps")

    events = [
      JSON.parse(
        %({"event_type":"step.start","index":0,"step":{"type":"thought"}})),
      JSON.parse(
        %({"event_type":"step.delta","index":0,"delta":{"type":"thought_signature","signature":"streamed"}})),
      JSON.parse(%({"event_type":"step.stop","index":0})),
      JSON.parse(
        %({"event_type":"step.start","index":1,"step":{"type":"model_output"}})),
      JSON.parse(
        %({"event_type":"step.delta","index":1,"delta":{"type":"text","text":"capt"}})),
      JSON.parse(
        %({"event_type":"step.delta","index":1,"delta":{"type":"text","text":"ured"}})),
      JSON.parse(%({"event_type":"step.stop","index":1})),
    ]
    created = JSON.parse(<<-JSON)
      {"event_type":"interaction.created","interaction":{
        "id":#{resource["id"].to_json},"model":#{resource["model"].to_json},
        "object":"interaction","status":"in_progress"}}
      JSON
    completed = JSON::Any.new({
      "event_type"  => JSON::Any.new("interaction.completed"),
      "interaction" => resource,
    })
    events.unshift(created)
    events << completed

    wire = Crig::Providers::Gemini::Interactions::Wire::Interactions.new(
      Crig::Providers::Gemini::GeminiConfig.new("test-key"),
      "gemini-3-flash-preview",
    )
    frames = events.map { |event| Crig::HttpClient::WireFrame.text(event.to_json) }
    unary_raw, streamed_raw = RawParity.raw_pair(wire, recorded.body, frames)

    minted = ["/steps/0/signature"]
    RawParity.comparable(unary_raw, minted).should eq(RawParity.comparable(streamed_raw, minted))
    streamed_raw["steps"][0]["signature"].as_s.should eq("streamed")
  end

  # Every turn the corpus records both unary and streamed (the same request body,
  # streaming switches aside, sent to the same endpoint) has a row above, so such
  # a pair cannot go unchecked.
  it "leaves no recorded pair without a row" do
    rows = [] of {String, String, String}
    RAW_PAIRS.each do |pair|
      rows << {pair.provider, RawParity.numbered(pair.unary), RawParity.numbered(pair.streamed)}
    end
    REGISTERED_PAIRS.each do |registered|
      rows << {
        registered.provider,
        RawParity.numbered(registered.unary),
        RawParity.numbered(registered.streamed),
      }
    end
    CHECKED_ELSEWHERE.each do |provider, unary, streamed|
      rows << {provider, RawParity.numbered(unary), RawParity.numbered(streamed)}
    end

    missing = [] of String
    raw_pair_turns.each do |(provider, _endpoint, _body), (unary, streamed)|
      next if unary.empty? || streamed.empty?

      covered = rows.any? do |(row, row_unary, row_streamed)|
        row == provider && unary.includes?(row_unary) && streamed.includes?(row_streamed)
      end
      missing << "#{provider}: #{unary.first} <-> #{streamed.first}" unless covered
    end
    missing.should be_empty
  end
end
