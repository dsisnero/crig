require "../spec_helper"

# The round-trip legs upstream restates per provider configuration
# (`wire/secret/tests.rs`): a configuration a host may persist carries no
# credential, and reloading it reports no credential rather than the sentinel.
#
# Every wire the configuration builds stores too (see
# `spec/crig/providers/openai/wire/wire_storage_spec.cr`), so a wire's leg here
# reloads the configuration and rebuilds the wire from it: the same observable
# contract, and the one a host that keeps only the configuration has.
def openai_config_reloads_without_its_credential(
  config : Crig::Providers::OpenAI::OpenAIConfig,
  key : String,
) : Nil
  config.api_key.empty?.should be_false
  json = config.to_json
  json.includes?(key).should be_false
  json.includes?(Crig::Wire::Secret::REDACTED).should be_true
  config.inspect.includes?(key).should be_false

  reloaded = Crig::Providers::OpenAI::OpenAIConfig.from_json(json)
  reloaded.api_key.empty?.should be_true
end

# A minimal turn, for a probe that only reads the request envelope.
def openai_config_probe_request : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("probe")],
  )
end

# Every header one encode produced, as one searchable string.
def openai_config_request_envelope(
  wire : Crig::Providers::OpenAI::Wire::Chat::ChatWire | Crig::Providers::OpenAI::Responses,
) : String
  encoded = wire.encode(openai_config_probe_request, Crig::Wire::Mode::Unary)
  encoded.request.headers.map { |name, value| "#{name}: #{value}" }.join("\n")
end

# Assert the wire sends `key`, and that rebuilding it from its own stored
# configuration sends the redaction sentinel nowhere.
def openai_config_wire_sends_no_sentinel(
  config : Crig::Providers::OpenAI::OpenAIConfig,
  key : String,
  & : Crig::Providers::OpenAI::OpenAIConfig -> Crig::Providers::OpenAI::Wire::Chat::ChatWire | Crig::Providers::OpenAI::Responses
) : Nil
  sent = openai_config_request_envelope(yield config)
  sent.includes?(key).should be_true

  reloaded = Crig::Providers::OpenAI::OpenAIConfig.from_json(config.to_json)
  openai_config_request_envelope(yield reloaded).includes?("redacted").should be_false
end
