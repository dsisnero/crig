require "../spec_helper"

# The turns several Responses specs fold (upstream
# `providers/openai/responses_api/wire/tests.rs`, `streaming/tests.rs`): a
# streamed reply built from `data:` events, the unary body its terminal event
# restates, and the items they carry. Shared so part-fold and wire-fold specs
# describe the same turns.
alias ResponsesFoldFixtures = Crig::Providers::OpenAI::ResponsesFoldFixtures

module Crig::Providers::OpenAI::ResponsesFoldFixtures
  def self.sse(events : Array(JSON::Any)) : String
    events.map { |event| "data: #{event.to_json}\n\n" }.join
  end

  # The unary body of a streamed turn: the `response` object its terminal
  # event restates, which is the shape the unary endpoint answers with.
  def self.terminal_body(events : Array(JSON::Any)) : String
    terminal = events.reverse.find do |event|
      ["response.completed", "response.incomplete"].includes?(event["type"]?.try(&.as_s?))
    end || raise "the stream ends with a terminal event"
    terminal["response"].to_json
  end

  def self.usage(input : Int64, output : Int64) : JSON::Any
    JSON.parse({"input_tokens" => input, "output_tokens" => output, "total_tokens" => input + output}.to_json)
  end

  def self.completed(sequence : Int64, output : Array(JSON::Any), usage : JSON::Any) : JSON::Any
    JSON.parse({
      "type"            => "response.completed",
      "sequence_number" => sequence,
      "response"        => {
        "id"         => "resp_1",
        "object"     => "response",
        "created_at" => 1,
        "status"     => "completed",
        "model"      => "gpt-4o",
        "usage"      => usage,
        "output"     => output,
        "tools"      => [] of JSON::Any,
      },
    }.to_json)
  end

  def self.message_item(id : String, text : String, status : String = "completed") : JSON::Any
    JSON.parse({
      "type"    => "message",
      "id"      => id,
      "status"  => status,
      "role"    => "assistant",
      "content" => [
        {"type" => "output_text", "annotations" => [] of JSON::Any, "text" => text},
      ],
    }.to_json)
  end

  def self.function_call_item(id : String, call_id : String, name : String, arguments : String) : JSON::Any
    JSON.parse({
      "type"      => "function_call",
      "id"        => id,
      "call_id"   => call_id,
      "name"      => name,
      "arguments" => arguments,
      "status"    => "completed",
    }.to_json)
  end

  # The unary fold of a turn's body, as the model's `completion` does.
  def self.model_folded_unary(body : String) : Crig::Completion::CompletionResponse(JSON::Any)
    Crig::Providers::OpenAI::CompletionResponsePayload.from_json(body).to_completion_response
  end

  # The streamed fold of a turn, as the model's `stream` does.
  def self.model_folded_stream(events : Array(JSON::Any)) : Crig::Completion::CompletionResponse(JSON::Any)
    Crig::Providers::OpenAI::ResponsesCompletionModel.new(
      Crig::Providers::OpenAI::Client.new("test-key"), "gpt-4o"
    ).completion_from_sse(sse(events))
  end

  def self.event(type : String, sequence : Int64, fields : Hash(String, JSON::Any) = {} of String => JSON::Any) : JSON::Any
    value = {"type" => JSON::Any.new(type), "sequence_number" => JSON::Any.new(sequence)}
    fields.each { |key, field| value[key] = field }
    JSON.parse(value.to_json)
  end
end
