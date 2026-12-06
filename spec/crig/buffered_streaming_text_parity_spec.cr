require "../spec_helper"

# Model whose buffered completion and raw stream both yield "Paris" with usage.
class ParisParityModel
  include Crig::Completion::CompletionModel

  def completion(request : Crig::Completion::Request::CompletionRequest) : Crig::Completion::CompletionResponse(String)
    Crig::Completion::CompletionResponse(String).new(
      Crig::OneOrMany(Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.text("Paris")
      ),
      Crig::Completion::Usage.new(input_tokens: 4, output_tokens: 1, total_tokens: 5),
      "raw",
    )
  end

  def stream(request : Crig::Completion::Request::CompletionRequest)
    SpecNative.text_reply(
      "Paris",
      usage: Crig::Completion::Usage.new(input_tokens: 4, output_tokens: 1, total_tokens: 5),
    )
  end

  def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
    Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt)
  end
end

module Crig
  describe "buffered_streaming_text_parity conformance" do
    it "returns equivalent text and usage from buffered and streamed surfaces" do
      model = ParisParityModel.new
      request = model.completion_request("Answer with exactly the single word Paris.")
        .temperature(0.0)
        .max_tokens(32)
        .build

      buffered = model.completion(request)
      buffered_text = buffered.choice.to_a.compact_map(&.text).map(&.text).join

      stream = model.stream(request)
      streamed_text = String.build do |io|
        while item = stream.next_item
          if event = item.event
            io << event.text if event.event.text?
          end
        end
      end
      streamed_usage = stream.finish.usage

      normalize = ->(text : String) { text.strip.strip { |c| !c.alphanumeric? } }
      buffered_answer = normalize.call(buffered_text)
      streamed_answer = normalize.call(streamed_text)

      buffered_answer.downcase.should eq("paris")
      streamed_answer.downcase.should eq("paris")
      buffered.usage.has_values?.should be_true
      streamed_usage.should_not be_nil
      streamed_usage.try(&.has_values?).should be_true
    end
  end
end
