# The Responses restatement harness (upstream
# `responses_api/streaming/tests.rs`'s helpers): a whole reply restated as the
# stream a provider would send for it, and the two folds compared.
module ResponsesStreamingCorpus
  alias C = Crig::Completion
  alias O = Crig::Providers::OpenAI

  def self.wire
    O::OpenAIConfig.with_key(O::Wire::Dialects::OPENAI, "test-key").responses("gpt-5.4")
  end

  def self.request(prompt : String = "hello") : C::Request::CompletionRequest
    C::Request::CompletionRequest.new(chat_history: [C::Message.user(prompt)])
  end

  def self.sample_response(status : String) : JSON::Any
    JSON.parse(%({"id":"resp_123","object":"response","created_at":0,"status":#{status.to_json},"model":"gpt-5.4","output":[],"tools":[]}))
  end

  def self.event(type : String, **fields) : JSON::Any
    hash = {"type" => JSON::Any.new(type)}
    fields.each { |key, value| hash[key.to_s] = value.is_a?(JSON::Any) ? value : JSON::Any.new(value) }
    JSON::Any.new(hash)
  end

  def self.item_done(index : Int64, sequence : Int64, item : JSON::Any) : JSON::Any
    event("response.output_item.done", output_index: index, sequence_number: sequence, item: item)
  end

  def self.item_added(index : Int64, sequence : Int64, item : JSON::Any) : JSON::Any
    event("response.output_item.added", output_index: index, sequence_number: sequence, item: item)
  end

  def self.message(id : String, text : String, phase : String? = nil) : JSON::Any
    item = JSON.parse({
      "type"    => "message",
      "id"      => id,
      "role"    => "assistant",
      "status"  => "completed",
      "content" => [{"type" => "output_text", "annotations" => [] of JSON::Any, "logprobs" => [] of JSON::Any, "text" => text}],
    }.to_json)
    item.as_h["phase"] = JSON::Any.new(phase) if phase
    item
  end

  def self.reasoning(id : String, summaries : Array(String)) : JSON::Any
    JSON.parse({
      "type"              => "reasoning",
      "id"                => id,
      "summary"           => summaries.map { |text| {"type" => "summary_text", "text" => text} },
      "encrypted_content" => "ciphertext-of-#{id}",
    }.to_json)
  end

  def self.function_call(id : String, call_id : String, arguments : String) : JSON::Any
    JSON.parse({
      "type"      => "function_call",
      "id"        => id,
      "call_id"   => call_id,
      "name"      => "lookup",
      "arguments" => arguments,
      "status"    => "completed",
    }.to_json)
  end

  # A reply carrying every kind of output item the wire distinguishes, and a
  # kind and a field no version of rig has seen.
  def self.every_kind : Array(JSON::Any)
    [
      reasoning("rs_1", ["Planning.", "Checking twice."]),
      message("msg_1", "Looking it up."),
      function_call("fc_1", "call_1", %({"q":"rig"})),
      JSON.parse(%({
        "type": "custom_tool_call", "id": "ctc_1", "call_id": "call_2",
        "name": "apply_patch", "input": "*** Begin Patch"
      })),
      JSON.parse(%({
        "type": "web_search_call", "id": "ws_1", "status": "completed",
        "action": { "type": "search", "query": "rig" }
      })),
      JSON.parse(%({"type": "compaction", "id": "cmp_1", "encrypted_content": "compacted"})),
      JSON.parse(%({
        "type": "computer_call", "id": "cu_1", "call_id": "call_3",
        "action": { "type": "click", "x": 1, "y": 2 }, "status": "completed"
      })),
      JSON.parse(%({
        "type": "message", "id": "msg_2", "role": "assistant", "status": "completed",
        "phase": "final_answer", "future_field": { "nested": [1, 2] },
        "content": [
          { "type": "output_text", "annotations": [{ "type": "url_citation", "url": "https://rig.rs" }], "text": "Rig is " },
          { "type": "refusal", "refusal": "all I can say." }
        ]
      })),
      JSON.parse(%({"type": "future_item", "id": "fut_1", "payload": { "kept": true }})),
    ]
  end

  def self.whole_body(output : Array(JSON::Any)) : JSON::Any
    body = sample_response("completed")
    body.as_h["output"] = JSON::Any.new(output)
    body
  end

  def self.whole(output : Array(JSON::Any)) : C::CompletionResponse(JSON::Any)
    whole_document(whole_body(output))
  end

  def self.whole_document(document : JSON::Any) : C::CompletionResponse(JSON::Any)
    O.decode_terminal_response(wire, request, document)
  end

  def self.stream(events : Array(JSON::Any)) : C::CompletionResponse(JSON::Any)
    stream_with(wire, events)
  end

  def self.stream_with(wire, events : Array(JSON::Any)) : C::CompletionResponse(JSON::Any)
    frames = events.map { |event| Crig::HttpClient::WireFrame.text(event.to_json) }
    stream = Crig::Driver::Model.new(wire, WireSpecStreamTransport.new(frames)).stream(request)
    while stream.next_item
    end
    stream.finish
  end

  def self.completed_with(sequence : Int64, output : Array(JSON::Any)) : JSON::Any
    response = sample_response("completed")
    response.as_h["output"] = JSON::Any.new(output)
    event("response.completed", sequence_number: sequence, response: response)
  end

  # `text` in two deltas, so a restatement is never one fragment.
  def self.halves(text : String) : Array(String)
    cut = text.size // 2
    [text.byte_slice(0, cut), text.byte_slice(cut, text.size - cut)]
  end

  # The stream a Responses endpoint sends for `output`: each item added with no
  # content, its text in deltas, then done; then `response.completed` restating
  # the output.
  def self.restated(output : Array(JSON::Any)) : Array(JSON::Any)
    restated_body(whole_body(output))
  end

  # `restated` for a whole response `body`, which the stream's terminal restates.
  def self.restated_body(body : JSON::Any) : Array(JSON::Any)
    created = JSON.parse(body.to_json)
    created.as_h["status"] = JSON::Any.new("in_progress")
    created.as_h["output"] = JSON::Any.new([] of JSON::Any)
    events = [event("response.created", sequence_number: 0, response: created)]
    output = body["output"].as_a
    output.each_with_index do |item, index|
      added = JSON.parse(item.to_json)
      case item["type"]?.try(&.as_s?)
      when "message"
        added.as_h["content"] = JSON::Any.new([] of JSON::Any)
        added.as_h["status"] = JSON::Any.new("in_progress")
      when "reasoning"
        added.as_h["summary"] = JSON::Any.new([] of JSON::Any)
        added.as_h.delete("content")
        added.as_h.delete("encrypted_content")
      when "function_call"
        added.as_h["arguments"] = JSON::Any.new("")
      end
      events << item_added(index.to_i64, events.size.to_i64, added)
      cases = case item["type"]?.try(&.as_s?)
              when "message"
                item["content"].as_a.each_with_index.map do |part, at|
                  if part["type"]?.try(&.as_s?) == "refusal"
                    {"response.refusal.delta", "content_index", at, part["refusal"]?.try(&.as_s?) || ""}
                  else
                    {"response.output_text.delta", "content_index", at, part["text"]?.try(&.as_s?) || ""}
                  end
                end
              when "reasoning"
                item["summary"].as_a.each_with_index.map do |part, at|
                  {"response.reasoning_summary_text.delta", "summary_index", at, part["text"]?.try(&.as_s?) || ""}
                end
              when "function_call"
                [{"response.function_call_arguments.delta", "content_index", 0, item["arguments"]?.try(&.as_s?) || ""}]
              else
                [] of Tuple(String, String, Int32, String)
              end
      cases.each do |(kind, key, at, text)|
        halves(text).each do |half|
          fields = {"type" => JSON::Any.new(kind)}
          fields["item_id"] = item["id"]? || JSON::Any.new(nil)
          fields["output_index"] = JSON::Any.new(index.to_i64)
          fields[key] = JSON::Any.new(at.to_i64)
          fields["sequence_number"] = JSON::Any.new(events.size.to_i64)
          fields["delta"] = JSON::Any.new(half)
          events << JSON::Any.new(fields)
        end
      end
      events << item_done(index.to_i64, events.size.to_i64, item)
    end
    events << event("response.completed", sequence_number: events.size.to_i64, response: body)
    events
  end

  # The provider item each block holds: its native, or an opaque block's item.
  def self.natives(response : C::CompletionResponse(JSON::Any)) : Array(JSON::Any?)
    response.choice.map do |block|
      if opaque = block.opaque
        opaque.item
      else
        block.native_item
      end
    end
  end

  # `events` as a gateway that names no `output_index` streams them.
  def self.without_indices(events : Array(JSON::Any)) : Array(JSON::Any)
    events.map do |event|
      fields = event.as_h.dup
      fields.delete("output_index")
      JSON::Any.new(fields)
    end
  end

  # The `input` a request sends for `response`'s turn, on the same wire.
  def self.replayed_input(
    response : C::CompletionResponse(JSON::Any),
    wire = self.wire,
  ) : Array(JSON::Any)
    turn = response.message || raise "the reply is a turn"
    names = response.tool_calls.map(&.function.name).uniq
    tools = names.map do |name|
      C::ToolDefinition.new(name, "A tool", JSON.parse(%({"type": "object"})))
    end
    request = C::Request::CompletionRequest.new(
      chat_history: [C::Message.user("q"), turn, C::Message.user("next")],
      tools: tools,
    )
    prepared = Crig::Operation::Completion.new.prepare(request, wire)
    wire.responses_request(prepared, false)["input"].as_a
  end

  def self.replayed_ids(response : C::CompletionResponse(JSON::Any)) : Array(JSON::Any)
    replayed_input(response).compact_map(&.["id"]?)
  end

  # `turn` with each rig-issued call id replaced by its position, and the
  # fingerprints that cover those ids left out (upstream `history::numbered`).
  def self.numbered(turn : C::Message?) : String?
    return unless turn

    value = JSON.parse(turn.to_json)
    counter = [0]
    number(value, counter)
    value.to_json
  end

  private def self.number(value : JSON::Any, counter : Array(Int32)) : Nil
    case raw = value.raw
    when Hash
      raw.delete("fingerprint")
      if raw.has_key?("local")
        raw["local"] = JSON::Any.new(counter[0].to_i64)
        counter[0] += 1
      end
      raw.each_value { |entry| number(entry, counter) }
    when Array
      raw.each { |entry| number(entry, counter) }
    end
  end
end
