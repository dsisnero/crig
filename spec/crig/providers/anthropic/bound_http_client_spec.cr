require "../../../support/anthropic_native"

describe "Anthropic supplied HTTP client" do
  it "uses the bound client for unary requests and streams before EOF" do
    ready = Channel(Nil).new(1)
    finish = Channel(Nil).new(1)
    attempts = 0
    server = LocalSpecServer.start do |context|
      attempts += 1
      if attempts == 2
        context.response.content_type = "text/event-stream"
        context.response.print("data: #{MessagesNativeHistory.reply([MessagesNativeHistory.block(0, JSON.parse(%({"type":"text","text":"first"})))])[0].to_json}\n\n")
        context.response.print("data: #{JSON.parse(%({"type":"content_block_start","index":0,"content_block":{"type":"text","text":"first"}})).to_json}\n\n")
        context.response.flush
        ready.send(nil)
        finish.receive
        context.response.print("data: {\"type\":\"content_block_stop\",\"index\":0}\n\ndata: {\"type\":\"message_delta\",\"delta\":{\"stop_reason\":\"end_turn\"},\"usage\":{\"output_tokens\":1}}\n\n")
      else
        context.response.content_type = "application/json"
        context.response.print(MessagesNativeHistory.whole([JSON.parse(%({"type":"text","text":"unary"}))]).to_json)
      end
    end
    raise "localhost required" unless server
    begin
      http = HTTP::Client.new(URI.parse(server.base_url))
      client = Crig::Providers::Anthropic::Client.builder.api_key("key").base_url("http://unused.invalid").http_client(http).build
      model = client.completion_model(AnthropicNative::MODEL)
      model.completion(AnthropicNative.request).choice.first.text.not_nil!.text.should eq("unary")
      stream = model.stream(AnthropicNative.request)
      event = stream.next_item.not_nil!.event
      while event && !event.event.text?
        event = stream.next_item.not_nil!.event
      end
      ready.receive
      event.not_nil!.text.should eq("first")
      finish.send(nil)
      stream.finish.choice.first.text.not_nil!.text.should eq("first")
      server.requests.size.should eq(2)
      server.requests.all? { |record| record.headers["x-api-key"]? == "key" }.should be_true
    ensure
      finish.send(nil) unless finish.closed?
      server.close
    end
  end
end
