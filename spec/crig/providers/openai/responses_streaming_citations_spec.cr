require "../../../spec_helper"

module Crig::Providers::OpenAI
  # Helpers mirroring upstream `responses_api/streaming/tests.rs` fixtures for
  # the streamed citation/annotation cases (upstream #2636).
  module ResponsesCitationFixtures
    def self.url_citation(start_index : Int64, end_index : Int64, url : String) : JSON::Any
      JSON.parse({
        "type"        => "url_citation",
        "start_index" => start_index,
        "end_index"   => end_index,
        "url"         => url,
        "title"       => "Source",
      }.to_json)
    end

    def self.annotated_message(id : String, parts : Array(Tuple(String, Array(JSON::Any)))) : JSON::Any
      content = parts.map do |(text, annotations)|
        {"type" => JSON::Any.new("output_text"), "text" => JSON::Any.new(text), "annotations" => JSON::Any.new(annotations)}
      end
      JSON.parse({
        "type"    => "message",
        "id"      => id,
        "role"    => "assistant",
        "status"  => "completed",
        "content" => content,
      }.to_json)
    end

    def self.text_delta(item_id : String, output_index : Int64, content_index : Int64, sequence : Int64, delta : String) : JSON::Any
      JSON.parse({
        "type"            => "response.output_text.delta",
        "item_id"         => item_id,
        "output_index"    => output_index,
        "content_index"   => content_index,
        "sequence_number" => sequence,
        "delta"           => delta,
      }.to_json)
    end

    def self.item_done(output_index : Int64, sequence : Int64, item : JSON::Any) : JSON::Any
      JSON.parse({
        "type"            => "response.output_item.done",
        "output_index"    => output_index,
        "sequence_number" => sequence,
        "item"            => item,
      }.to_json)
    end

    def self.completed_with(sequence : Int64, output : Array(JSON::Any)) : JSON::Any
      JSON.parse({
        "type"            => "response.completed",
        "sequence_number" => sequence,
        "response"        => {
          "id"         => "resp_1",
          "object"     => "response",
          "created_at" => 0,
          "status"     => "completed",
          "model"      => "gpt-5.3-codex",
          "usage"      => {"input_tokens" => 1, "output_tokens" => 1, "total_tokens" => 2},
          "output"     => output,
          "tools"      => [] of JSON::Any,
        },
      }.to_json)
    end

    def self.body(events : Array(JSON::Any)) : String
      events.map { |event| "data: #{event.to_json}\n\n" }.join
    end

    def self.model : ResponsesCompletionModel
      ResponsesCompletionModel.new(Client.new("test-key"), "gpt-5.3-codex")
    end

    # The single aggregated text item a streamed reply ends with, if any.
    def self.ended_text(events : Array(JSON::Any)) : Crig::Completion::Text?
      raw_choices = model.parse_streaming_choices(body(events))
      response = Crig::StreamingCompletionResponse(
        Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse,
      ).from_raw_choices(raw_choices)

      text_items = response.choice.to_a.select(&.kind.text?)
      text_items.size.should eq(1)
      text_items.first.text
    end

    def self.annotations_of(text : Crig::Completion::Text?) : Array(JSON::Any)?
      text.try(&.additional_params).try do |params|
        params["openai_responses"]?.try(&.["annotations"]?).try(&.as_a?)
      end
    end
  end

  describe ResponsesCompletionModel do
    describe "streamed Responses citations (upstream #2636)" do
      it "attaches the annotations an output_item.done restates to the streamed text" do
        citation = ResponsesCitationFixtures.url_citation(0, 4, "https://a.example")
        text = ResponsesCitationFixtures.ended_text([
          ResponsesCitationFixtures.text_delta("msg_1", 0, 0, 1, "Rust "),
          ResponsesCitationFixtures.text_delta("msg_1", 0, 0, 2, "is fast."),
          ResponsesCitationFixtures.item_done(
            0,
            3,
            ResponsesCitationFixtures.annotated_message("msg_1", [{"Rust is fast.", [citation]}])
          ),
          ResponsesCitationFixtures.completed_with(4, [] of JSON::Any),
        ])

        text.try(&.text).should eq("Rust is fast.")
        ResponsesCitationFixtures.annotations_of(text).should eq([citation])
      end

      it "supplies annotations from the terminal for an item no output_item.done covered" do
        citation = ResponsesCitationFixtures.url_citation(0, 4, "https://a.example")
        message = ResponsesCitationFixtures.annotated_message("msg_1", [{"Rust is fast.", [citation]}])
        text = ResponsesCitationFixtures.ended_text([
          ResponsesCitationFixtures.text_delta("msg_1", 0, 0, 1, "Rust is fast."),
          ResponsesCitationFixtures.completed_with(2, [message]),
        ])

        text.try(&.text).should eq("Rust is fast.")
        ResponsesCitationFixtures.annotations_of(text).should eq([citation])
      end

      it "attaches annotations once when every snapshot restates them" do
        first = ResponsesCitationFixtures.url_citation(0, 4, "https://a.example")
        second = ResponsesCitationFixtures.url_citation(8, 12, "https://b.example")
        message = ResponsesCitationFixtures.annotated_message("msg_1", [{"Rust is fast.", [first, second]}])
        text = ResponsesCitationFixtures.ended_text([
          ResponsesCitationFixtures.text_delta("msg_1", 0, 0, 1, "Rust is fast."),
          ResponsesCitationFixtures.item_done(0, 5, message),
          ResponsesCitationFixtures.completed_with(6, [message]),
        ])

        text.try(&.text).should eq("Rust is fast.")
        ResponsesCitationFixtures.annotations_of(text).should eq([first, second])
      end

      it "adds no params when the annotations are empty" do
        message = ResponsesCitationFixtures.annotated_message("msg_1", [{"hi", [] of JSON::Any}])
        text = ResponsesCitationFixtures.ended_text([
          ResponsesCitationFixtures.text_delta("msg_1", 0, 0, 1, "hi"),
          ResponsesCitationFixtures.item_done(0, 2, message),
          ResponsesCitationFixtures.completed_with(3, [message]),
        ])

        text.try(&.text).should eq("hi")
        text.try(&.additional_params).should be_nil
      end

      it "publishes a message stated only by snapshots, with its annotations" do
        first = ResponsesCitationFixtures.url_citation(0, 4, "https://a.example")
        second = ResponsesCitationFixtures.url_citation(0, 4, "https://b.example")
        message = ResponsesCitationFixtures.annotated_message(
          "msg_1",
          [{"Part one.", [first]}, {"Part two.", [second]}]
        )
        text = ResponsesCitationFixtures.ended_text([
          ResponsesCitationFixtures.item_done(0, 1, message),
          ResponsesCitationFixtures.completed_with(2, [message]),
        ])

        text.try(&.text).should eq("Part one.Part two.")
        ResponsesCitationFixtures.annotations_of(text).should eq([first, second])
      end

      it "attaches annotations beside an interleaved function call" do
        citation = ResponsesCitationFixtures.url_citation(0, 4, "https://a.example")
        call = JSON.parse(%({
          "type":"function_call","id":"fc_1","call_id":"call_1","name":"lookup",
          "arguments":"{\\"q\\":\\"rust\\"}","status":"completed"
        }))
        message = ResponsesCitationFixtures.annotated_message("msg_1", [{"Rust is fast.", [citation]}])
        raw_choices = ResponsesCitationFixtures.model.parse_streaming_choices(
          ResponsesCitationFixtures.body([
            ResponsesCitationFixtures.text_delta("msg_1", 0, 0, 1, "Rust is fast."),
            JSON.parse(%({
              "type":"response.output_item.added","output_index":1,"sequence_number":2,"item":#{call.to_json}
            })),
            JSON.parse(%({
              "type":"response.function_call_arguments.delta","item_id":"fc_1","output_index":1,
              "sequence_number":3,"delta":"{\\"q\\":\\"rust\\"}"
            })),
            ResponsesCitationFixtures.item_done(0, 4, message),
            ResponsesCitationFixtures.item_done(1, 5, call),
            ResponsesCitationFixtures.completed_with(6, [message, call]),
          ])
        )

        response = Crig::StreamingCompletionResponse(
          Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse,
        ).from_raw_choices(raw_choices)
        text_items = response.choice.to_a.select(&.kind.text?)
        text_items.size.should eq(1)
        ResponsesCitationFixtures.annotations_of(text_items.first.text).should eq([citation])
      end
    end
  end
end
