require "../../../../support/anthropic_native"

describe "original Messages event samples" do
  it "every_messages_event_has_a_sample" do
    decoder = AnthropicNative.wire.decoder
    samples = [
      %({"type":"message_start","message":null}),
      %({"type":"message","id":"msg_1","role":"assistant","model":"m","content":[],"stop_reason":"end_turn","stop_sequence":null,"usage":{"input_tokens":1,"output_tokens":1}}),
      %({"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}),
      %({"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"x"}}),
      %({"type":"content_block_stop","index":0}),
      %({"type":"message_delta","delta":{"stop_reason":"end_turn","stop_sequence":null},"usage":{"output_tokens":1}}),
      %({"type":"message_stop"}),
      %({"type":"ping"}),
      %({"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}),
    ]
    seen = samples.map do |sample|
      event = decoder.classify(Crig::HttpClient::WireFrame.text(sample))
      event.kind.known?.should be_true
      event.known.as(Crig::Providers::Anthropic::Wire::MessagesEvent).kind
    end
    seen.sort.should eq(Crig::Providers::Anthropic::Wire::MessagesDecoder::KNOWN_EVENT_TYPES.sort)
  end
end
