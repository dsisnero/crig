require "../../spec_helper"

# A model erased to its operation (upstream `driver::DynModel`, #2538): what a
# consumer stores when it holds any completion model without naming its wire and
# transport. Erasing runs the same driver, so the erased and direct paths agree.
private def model_over(*frames : String)
  Crig::Driver::Model.new(CompletionSpecWire.new, WireSpecStreamTransport.new(stream_frames(*frames)))
end

private def a_request : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("hi")],
  )
end

private def stream_texts(stream) : Array(String)
  texts = [] of String
  while item = stream.next_item
    if text = item.event.try(&.text)
      texts << text
    end
  end
  texts
end

describe "an erased model" do
  it "names its wire" do
    erased = model_over("start", "hello", "end").erase

    erased.name.should eq("completion-spec")
    erased.id.should eq("spec-1")
    erased.capabilities.completion.composes_native_output_with_tools?
      .should eq(CompletionSpecWire.new.describe.capabilities.completion.composes_native_output_with_tools?)
  end

  it "answers a unary call exactly as the direct call does" do
    direct = model_over("start", "hello", "end").call(a_request)
    erased = model_over("start", "hello", "end").erase.call(a_request)

    erased.choice.map(&.as(Crig::Completion::AssistantContent).text.try(&.text))
      .should eq(direct.choice.map(&.as(Crig::Completion::AssistantContent).text.try(&.text)))
    erased.usage.should eq(direct.usage)
    erased.provider.should eq(direct.provider)
    erased.origin.response_id.should eq(direct.origin.response_id)
    erased.finish_reason.should eq(direct.finish_reason)
  end

  it "yields a streamed reply item for item" do
    direct = model_over("start", "he", "llo", "end").stream(a_request)
    erased = model_over("start", "he", "llo", "end").erase.stream(a_request)

    direct_texts = stream_texts(direct)
    erased_texts = stream_texts(erased)
    erased_texts.should eq(direct_texts)

    # Both fold to the same answer.
    erased.finish.to_json.should eq(direct.finish.to_json)
  end

  it "takes its request by value, and holds models of any wire in one collection" do
    # Upstream's `an_erased_call_on_a_borrowed_prompt_outlives_the_prompt` is a
    # borrow-checker fact; Crystal states it as value semantics — the call owns
    # what it sends, so a temporary request is enough.
    model_over("start", "hi", "end").erase
      .call(
        Crig::Completion::Request::CompletionRequest.new(
          chat_history: [Crig::Completion::Message.user("hi")],
        ),
      )

    # Erased handles of one operation share their type whatever their wire, so a
    # consumer can hold several.
    erased = [
      model_over("start", "hi", "end").erase,
      model_over("start", "yo", "end").erase,
    ]
    erased.map(&.name).should eq(["completion-spec", "completion-spec"])
    erased.each(&.call(a_request).provider.should(eq("completion-spec")))
  end
end
