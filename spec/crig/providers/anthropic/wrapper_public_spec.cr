require "../../../support/anthropic_native"

describe "public Messages gateway consumers" do
  it "uses the serving dialect for MiniMax, Z.AI and Xiaomi unary and SSE calls" do
    {% for entry in [{Crig::Providers::MiniMax, "minimax", "MiniMax-M3"}, {Crig::Providers::ZAI, "zai", "glm-5"}, {Crig::Providers::XiaomiMimo, "xiaomimimo", "mimo-v2-pro"}] %}
      [false, true].each do |streamed|
        server = LocalSpecServer.start do |context|
          item = JSON.parse(%({"type":"text","text":"ok"}))
          context.response.content_type = streamed ? "text/event-stream" : "application/json"
          if streamed
            MessagesNativeHistory.reply([MessagesNativeHistory.block(0, item)]).each { |frame| context.response.print("data: #{frame.to_json}\n\n") }
          else
            context.response.print(MessagesNativeHistory.whole([item]).to_json)
          end
        end
        raise "localhost required" unless server
        begin
          client = {{entry[0]}}::AnthropicClient.new("key", server.base_url, "2023-06-01", ["beta"])
          model = client.completion_model({{entry[2]}})
          response = streamed ? model.stream(AnthropicNative.request).finish : model.completion(AnthropicNative.request)
          response.origin.provider.should eq({{entry[1]}})
          response.origin.api.as_str.should eq("anthropic.messages")
          response.choice.first.text.not_nil!.text.should eq("ok")
          server.requests.first.path.should eq("/v1/messages")
          server.requests.first.headers["anthropic-beta"].should eq("beta")
          server.requests.first.headers["x-api-key"].should eq("key")
        ensure
          server.close
        end
      end
    {% end %}
  end
end
