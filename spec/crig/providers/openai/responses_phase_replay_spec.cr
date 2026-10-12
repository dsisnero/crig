require "../../../spec_helper"

module Crig::Providers::OpenAI
  # Builds core assistant messages whose text blocks carry Responses-owned
  # extras, mirroring upstream `responses_api/stateless_replay_tests.rs`
  # (upstream #2639).
  module PhaseReplayFixtures
    def self.text_block(text : String, extras : Hash(String, JSON::Any)? = nil) : Crig::Completion::AssistantContent
      params = extras.try do |hash|
        JSON.parse({OPENAI_RESPONSES_EXTRAS_KEY => hash}.to_json)
      end
      Crig::Completion::AssistantContent.text(text, params)
    end

    def self.assistant_message(blocks : Array(Crig::Completion::AssistantContent), id : String? = nil) : Crig::Completion::Message
      Crig::Completion::Message.new(
        Crig::Completion::Message::Role::Assistant,
        Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many(
          blocks.map { |block| block.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent) }
        ),
        id,
      )
    end

    def self.replay(message : Crig::Completion::Message) : Array(InputItem)
      InputItem.from_completion_message(message)
    end

    def self.replayed_json(message : Crig::Completion::Message) : Array(JSON::Any)
      replay(message).map(&.to_json_value)
    end
  end

  # Minimal stream fixtures for the phase cases, mirroring upstream
  # `responses_api/streaming/tests.rs` (upstream #2639).
  module PhaseStreamFixtures
    def self.body(events : Array(JSON::Any)) : String
      events.map { |event| "data: #{event.to_json}\n\n" }.join
    end

    def self.item_added(output_index : Int64, sequence : Int64, item : JSON::Any) : JSON::Any
      JSON.parse({
        "type"            => "response.output_item.added",
        "output_index"    => output_index,
        "sequence_number" => sequence,
        "item"            => item,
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

    def self.message(id : String, text : String, phase : String? = nil) : JSON::Any
      fields = {
        "type"    => JSON::Any.new("message"),
        "id"      => JSON::Any.new(id),
        "role"    => JSON::Any.new("assistant"),
        "status"  => JSON::Any.new("completed"),
        "content" => JSON::Any.new([
          JSON.parse(%({"type":"output_text","text":#{text.to_json},"annotations":[]})),
        ]),
      }
      fields["phase"] = JSON::Any.new(phase) if phase
      JSON.parse(fields.to_json)
    end

    def self.streamed_text(events : Array(JSON::Any)) : Crig::Completion::Text?
      model = ResponsesCompletionModel.new(Client.new("test-key"), "gpt-5.3-codex")
      raw_choices = model.parse_streaming_choices(body(events))
      response = Crig::StreamingCompletionResponse(
        Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse,
      ).from_raw_choices(raw_choices)
      text_items = response.choice.to_a.select(&.kind.text?)
      text_items.size.should eq(1)
      text_items.first.text
    end

    def self.own_extras(text : Crig::Completion::Text?) : JSON::Any?
      text.try(&.additional_params).try { |params| params["openai_responses"]? }
    end
  end

  describe ResponsesCompletionModel do
    describe "streamed message phase (upstream #2639)" do
      it "carries a message's phase whichever restatement states it" do
        phased = PhaseStreamFixtures.message("msg_1", "Hello.", "commentary")
        bare = PhaseStreamFixtures.message("msg_1", "Hello.")

        {
          "added"    => {phased, bare, bare},
          "done"     => {bare, phased, bare},
          "terminal" => {bare, bare, phased},
          "all"      => {phased, phased, phased},
        }.each do |label, (added, done, terminal)|
          text = PhaseStreamFixtures.streamed_text([
            PhaseStreamFixtures.item_added(0, 1, added),
            PhaseStreamFixtures.text_delta("msg_1", 0, 0, 2, "Hel"),
            PhaseStreamFixtures.text_delta("msg_1", 0, 0, 3, "lo."),
            PhaseStreamFixtures.item_done(0, 4, done),
            PhaseStreamFixtures.completed_with(5, [terminal]),
          ])

          text.try(&.text).should eq("Hello."), label
          PhaseStreamFixtures.own_extras(text).should eq(JSON.parse(%({"phase":"commentary"}))), label
        end
      end

      it "adds no params for a null or absent phase" do
        [nil, "<absent>"].each do |phase|
          message = phase == "<absent>" ? PhaseStreamFixtures.message("msg_1", "Hello.") : PhaseStreamFixtures.message("msg_1", "Hello.", phase)
          text = PhaseStreamFixtures.streamed_text([
            PhaseStreamFixtures.item_added(0, 1, message),
            PhaseStreamFixtures.text_delta("msg_1", 0, 0, 2, "Hello."),
            PhaseStreamFixtures.item_done(0, 3, message),
            PhaseStreamFixtures.completed_with(4, [message]),
          ])

          text.try(&.text).should eq("Hello.")
          text.try(&.additional_params).should be_nil
        end
      end

      it "attaches phase beside interleaved reasoning and a tool call" do
        reasoning = JSON.parse(%({"type":"reasoning","id":"rs_1","summary":[],"encrypted_content":"opaque"}))
        message = PhaseStreamFixtures.message("msg_1", "Checking the weather.", "commentary")
        call = JSON.parse(%({
          "type":"function_call","id":"fc_1","call_id":"call_1","name":"get_weather",
          "arguments":"{\\"city\\":\\"Paris\\"}","status":"completed"
        }))
        text = PhaseStreamFixtures.streamed_text([
          PhaseStreamFixtures.item_added(0, 1, reasoning),
          PhaseStreamFixtures.item_done(0, 2, reasoning),
          PhaseStreamFixtures.item_added(1, 3, message),
          PhaseStreamFixtures.text_delta("msg_1", 1, 0, 4, "Checking the weather."),
          PhaseStreamFixtures.item_done(1, 5, message),
          PhaseStreamFixtures.item_added(2, 6, call),
          JSON.parse(%({"type":"response.function_call_arguments.delta","item_id":"fc_1","output_index":2,"sequence_number":7,"delta":"{\\"city\\":\\"Paris\\"}"})),
          PhaseStreamFixtures.item_done(2, 8, call),
          PhaseStreamFixtures.completed_with(9, [reasoning, message, call]),
        ])

        text.try(&.text).should eq("Checking the weather.")
        PhaseStreamFixtures.own_extras(text).should eq(JSON.parse(%({"phase":"commentary"})))
      end
    end
  end

  describe InputItem do
    describe "assistant message phase replay (upstream #2639)" do
      it "joins the text blocks of one message item and never repeats an id" do
        blocks = [
          PhaseReplayFixtures.text_block("one", {"message_id" => JSON::Any.new("msg_1"), "phase" => JSON::Any.new("commentary")}),
          PhaseReplayFixtures.text_block("two", {"message_id" => JSON::Any.new("msg_2"), "phase" => JSON::Any.new("final_answer")}),
          PhaseReplayFixtures.text_block("three", {"message_id" => JSON::Any.new("msg_1"), "phase" => JSON::Any.new("commentary")}),
          PhaseReplayFixtures.text_block("four"),
        ]

        items = PhaseReplayFixtures.replayed_json(
          PhaseReplayFixtures.assistant_message(blocks, "msg_2")
        )

        items.map { |item| {item["type"].as_s, item["id"].as_s, item["phase"].as_s} }.should eq([
          {"message", "msg_1", "commentary"},
          {"message", "msg_2", "final_answer"},
        ])
        items[0]["content"].as_a.map { |block| block["text"].as_s }.should eq(["one", "three"])
        items[1]["content"].as_a.map { |block| block["text"].as_s }.should eq(["two", "four"])
        items.each do |item|
          item["content"].as_a.each do |block|
            fields = block.as_h?
            fields.try(&.has_key?("phase")).should_not be_true
            fields.try(&.has_key?("message_id")).should_not be_true
          end
        end
      end

      it "replays id-less text with its phase and without content extras" do
        citation = JSON.parse(%({"type":"url_citation","url":"https://example.com"}))
        blocks = [
          PhaseReplayFixtures.text_block(
            "Let me think.",
            {"phase" => JSON::Any.new("commentary"), "annotations" => JSON::Any.new([citation])}
          ),
          PhaseReplayFixtures.text_block("Apple."),
        ]

        items = PhaseReplayFixtures.replayed_json(
          PhaseReplayFixtures.assistant_message(blocks, nil)
        )

        items.should eq([
          JSON.parse(%({"type":"message","role":"assistant","status":"completed","phase":"commentary","content":[{"type":"output_text","text":"Let me think."}]})),
          JSON.parse(%({"type":"message","role":"assistant","content":"Apple."})),
        ])
      end

      it "folds a multi-message reply so replay resends each item with its phase and id" do
        payload = CompletionResponsePayload.from_json(%({
          "id":"resp_1","object":"response","created_at":0,"status":"completed","model":"gpt-5.3-codex",
          "output":[
            {"type":"message","id":"msg_1","role":"assistant","status":"completed","phase":"commentary","content":[{"type":"output_text","text":"Let me think.","annotations":[]}]},
            {"type":"message","id":"msg_2","role":"assistant","status":"completed","phase":"final_answer","content":[{"type":"output_text","text":"Apple.","annotations":[]}]}
          ],
          "usage":{"input_tokens":1,"output_tokens":1,"total_tokens":2}
        }))
        core = payload.to_completion_response
        content = core.choice.to_a.map(&.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent))
        history = Crig::Completion::Message.new(
          Crig::Completion::Message::Role::Assistant,
          Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many(content),
          "msg_2",
        )

        items = PhaseReplayFixtures.replayed_json(history)
        items.map { |item| {item["id"].as_s, item["phase"].as_s, item["content"].as_a.first["text"].as_s} }.should eq([
          {"msg_1", "commentary", "Let me think."},
          {"msg_2", "final_answer", "Apple."},
        ])
      end

      it "never lets phase ride a user message" do
        params = JSON.parse(%({"openai_responses":{"phase":"final_answer","message_id":"msg_1"}}))
        content = Crig::Completion::UserContent.new(
          Crig::Completion::UserContent::Kind::Text,
          text: Crig::Completion::Text.new("hi", params),
        )
        user = Crig::Completion::Message.new(
          Crig::Completion::Message::Role::User,
          Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).one(
            content.as(Crig::Completion::UserContent | Crig::Completion::AssistantContent)
          ),
        )

        item = InputItem.from_completion_message(user).first.to_json_value
        item["phase"]?.should be_nil
        item["id"]?.should be_nil
      end
    end
  end
end
