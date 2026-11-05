require "../../../spec_helper"

describe "OpenRouter streaming truncation" do
  it "drops a partial tool call when native max_output_tokens is the terminal reason" do
    response = Crig::Providers::OpenRouter.send_compatible_streaming_response(<<-SSE)
data: {"id":"gen-native-truncated","model":"anthropic/claude-haiku-4.5","choices":[{"index":0,"delta":{"role":"assistant","content":"still useful","tool_calls":[{"index":0,"id":"call_1","type":"function","function":{"name":"lookup","arguments":"{\\"q\\":"}}]},"finish_reason":null,"native_finish_reason":null}]}

data: {"id":"gen-native-truncated","model":"anthropic/claude-haiku-4.5","choices":[{"index":0,"delta":{},"finish_reason":null,"native_finish_reason":"max_output_tokens"}]}

data: [DONE]
SSE

    items = response.consume
    items.any?(&.kind.tool_call?).should be_false
    response.to_completion_response.finish_reason.not_nil!.kind.length?.should be_true
  end

  it "keeps an explicit tool_calls terminal loud even when native metadata says length" do
    error = expect_raises(Crig::ProviderError, /malformed JSON/) do
      Crig::Providers::OpenRouter.send_compatible_streaming_response(<<-SSE)
data: {"id":"gen-normalized-wins","model":"anthropic/claude-haiku-4.5","choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"id":"call_1","type":"function","function":{"name":"lookup","arguments":"{\\"q\\":"}}]},"finish_reason":null,"native_finish_reason":null}]}

data: {"id":"gen-normalized-wins","model":"anthropic/claude-haiku-4.5","choices":[{"index":0,"delta":{},"finish_reason":"tool_calls","native_finish_reason":"max_output_tokens"}]}

data: [DONE]
SSE
    end

    # A tool block the provider declared complete carried input that is not
    # valid JSON is the unified malformed-tool-input failure (upstream
    # `error::MalformedToolInput`), not a bare kind-other error.
    error.malformed_input.should_not be_nil
    error.malformed_input.not_nil!.tool_name.should eq("lookup")
    error.retryable?.should be_false
  end
end
