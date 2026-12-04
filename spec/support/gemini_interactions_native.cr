require "./gemini_interactions"

module GeminiInteractionsNative
  alias C = Crig::Completion
  alias G = Crig::Providers::Gemini
  alias O = C::Options
  MODEL = "gemini-3-flash-preview"

  def self.wire(model = MODEL)
    G::GeminiConfig.new("k").interactions(model)
  end

  def self.request(history = [C::Message.user("q")], params = nil, options = O::GenerationOptions.new, temperature = nil)
    C::Request::CompletionRequest.new(chat_history: history, additional_params: params, options: options, temperature: temperature)
  end

  def self.sent(request, model = MODEL, prepare = true)
    wire = wire(model)
    request = Crig::Operation::Completion.new.prepare(request, wire.describe) if prepare
    JSON.parse(String.new(wire.encode(request, Crig::Wire::Mode::Unary).body.bytes || raise "body"))
  end

  def self.whole(steps : Array(JSON::Any), status = "completed", model = MODEL)
    gemini_interactions_unary({"id" => "int_1", "model" => model, "status" => status, "steps" => steps}.to_json, model)
  end

  def self.replayed(response, model = MODEL)
    history = [C::Message.user("q"), C::Message.from_json(response.message.not_nil!.to_json), C::Message.user("next")]
    request = request(history)
    response.tool_calls.each { |call| request.tools << C::ToolDefinition.new(call.function.name, "tool", JSON.parse("{}")) }
    sent(request, model)["input"].as_a.reject { |step| %w[user_input function_result].includes?(step["type"].as_s) }
  end
end
