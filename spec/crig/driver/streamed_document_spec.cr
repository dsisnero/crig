require "../../spec_helper"

# The driver records a streamed reply's document **when the reply ends**
# (upstream `driver/tests.rs`'s `a_stream_the_caller_stopped_polling_records_no_raw`
# and `a_streamed_reply_records_its_document_whole_cut_or_failed`): a stream still
# open states none, and a stream that ended — even cut short — states what its
# frames added up to.
# The echo wire's operation is the text-fragment stand-in, so its request is a
# label.
private def streamed_document_request : String
  "hi"
end

private def streamed_document_stream(frames : Array(String))
  Crig::Driver::Model.new(
    WireSpecStreamWire.new(WireSpecEchoDocument.new),
    WireSpecStreamTransport.new(frames.map { |text| Crig::HttpClient::WireFrame.text(text) }),
  ).stream(streamed_document_request)
end

describe "a streamed reply's document" do
  it "records none for a stream the caller stopped polling" do
    stream = streamed_document_stream(["hi ", "there"])

    stream.next_item.should_not be_nil
    stream.partial.raw.should eq(JSON.parse("null"))
  end

  it "records what its frames added up to, whole or cut short" do
    whole = streamed_document_stream(["hi ", "there", "stop"]).finish
    whole.raw.should eq(JSON.parse(%({"type":"message","text":"hi there"})))

    cut = streamed_document_stream(["hi "])
    expect_raises(Crig::ProviderError) do
      while cut.next_item
      end
    end
    # The reply was cut, not finished: what arrived is still its document.
    cut.partial.raw.should eq(JSON.parse(%({"type":"message","text":"hi "})))
  end
end
