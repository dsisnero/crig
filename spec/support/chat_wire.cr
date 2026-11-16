require "../spec_helper"

# The Chat wire built the way a host builds one: from a configuration, not from
# loose wire fields (upstream `OpenAIConfig::chat`, #2538). The wire's body is
# whatever the configuration's dialect says, so a cell that wants a rule the
# registry does not name states the dialect here.
def chat_wire_config(
  provider : String = "openai",
  quirks : Crig::Providers::OpenAI::Wire::Chat::Quirks = Crig::Providers::OpenAI::Wire::Chat::Quirks.openai,
  base_url : String = Crig::Providers::OpenAI::OPENAI_API_BASE_URL,
  api_key : String = "test-key",
  request_id_header : String? = nil,
  sub_route : Crig::Providers::OpenAI::Wire::SubRoute? = nil,
  api_version : String? = nil,
) : Crig::Providers::OpenAI::OpenAIConfig
  dialect = Crig::Providers::OpenAI::Wire::Dialect.new(
    name: provider,
    base_url: base_url,
    api_key_env: "CRIG_CHAT_WIRE_API_KEY",
    request_id_header: request_id_header,
    quirks: Crig::Providers::OpenAI::Wire::Quirks.new(chat: quirks),
  )
  config = Crig::Providers::OpenAI::OpenAIConfig.with_key(dialect, api_key)
  config = config.with_sub_route(sub_route) if sub_route
  config = config.with_api_version(api_version) if api_version
  config
end
