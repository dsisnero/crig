require "../../../../spec_helper"

# Ported from `providers/openai/responses_api/streaming/tests.rs`
# (upstream #2639 and the terminal-restatement cells): the terminal body states
# a turn the stream may have already delivered, an unusable restatement never
# becomes a tool call, item ids are the only identity a replayed message has,
# and a repaired stream still ties each message's text to its own phase.
module Crig::Providers::OpenAI
  module ResponsesRestatementFixtures
    def self.body(events : Array(JSON::Any)) : String
      events.map { |event| "data: #{event.to_json}\n\n" }.join
    end

    def self.message(id : String, text : String, phase : String? = nil, content : Array(JSON::Any)? = nil) : JSON::Any
      blocks = content || [JSON.parse(%({"type":"output_text","text":#{text.to_json},"annotations":[]}))]
      fields = {
        "type"    => JSON::Any.new("message"),
        "id"      => JSON::Any.new(id),
        "role"    => JSON::Any.new("assistant"),
        "status"  => JSON::Any.new("completed"),
        "content" => JSON::Any.new(blocks),
      }
      fields["phase"] = JSON::Any.new(phase) if phase
      JSON.parse(fields.to_json)
    end

    def self.annotated_message(id : String, text : String, citation : JSON::Any, phase : String) : JSON::Any
      JSON.parse({
        "type"    => "message",
        "id"      => id,
        "role"    => "assistant",
        "status"  => "completed",
        "phase"   => phase,
        "content" => [
          {"type" => "output_text", "text" => text, "annotations" => [citation]},
        ],
      }.to_json)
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

    def self.model : ResponsesCompletionModel
      ResponsesCompletionModel.new(Client.new("test-key"), "gpt-5.3-codex")
    end

    def self.folded(
      events : Array(JSON::Any),
      repair_envelopes : Bool = false,
    ) : Crig::StreamingCompletionResponse(Crig::Client::FinalCompletionResponse)
      choices, _final = responses_wire_choices(events, codex: repair_envelopes)
      Crig::StreamingCompletionResponse(Crig::Client::FinalCompletionResponse)
        .from_raw_choices(choices)
    end

    def self.texts(response : Crig::StreamingCompletionResponse(Crig::Client::FinalCompletionResponse)) : Array(String)
      response.choice.to_a.compact_map(&.text).map(&.text)
    end

    def self.replayed(response : Crig::StreamingCompletionResponse(Crig::Client::FinalCompletionResponse)) : Array(JSON::Any)
      message = response.to_completion_response.message.not_nil!
      InputItem.from_completion_message(message).map(&.to_json_value)
    end

    def self.own_extras(text : Crig::Completion::Text?) : JSON::Any?
      text.try(&.additional_params).try { |params| params[OPENAI_RESPONSES_EXTRAS_KEY]? }
    end

    # The same two cells through the Responses wire, which is where upstream's
    # decoder tests point: the fold attaches a message's extras to the part its
    # output slot built, so a stream that renames its events or whose indices
    # were repaired still ties each text to its own phase.
    def self.wire_folded(
      events : Array(JSON::Any),
      dialect : Crig::Providers::OpenAI::Wire::Dialect = Crig::Providers::OpenAI::Wire::Dialects::CHATGPT,
      model : String = "gpt-5.3-codex",
    ) : Crig::Completion::CompletionResponse(JSON::Any)
      chunks = events.map { |event| "data: #{event.to_json}\n\n".to_slice }
      client = HttpTransportSpecClient.new(chunks: chunks)
      wire = OpenAIConfig.with_key(dialect, "test-key").responses(model)
      request = Crig::Completion::Request::CompletionRequest.new(
        chat_history: [Crig::Completion::Message.user("probe")],
      )
      Crig::Driver::Model.new(wire, Crig::Driver::HttpTransport.new(client))
        .stream(request).finish
    end

    def self.wire_replayed(events : Array(JSON::Any)) : Array(JSON::Any)
      chunks = events.map { |event| "data: #{event.to_json}\n\n".to_slice }
      client = HttpTransportSpecClient.new(chunks: chunks)
      wire = OpenAIConfig.with_key(Crig::Providers::OpenAI::Wire::Dialects::CHATGPT, "test-key")
        .responses("gpt-5.3-codex")
      request = Crig::Completion::Request::CompletionRequest.new(
        chat_history: [Crig::Completion::Message.user("probe")],
      )
      response = Crig::Driver::Model.new(wire, Crig::Driver::HttpTransport.new(client))
        .stream(request).finish
      message = response.message
      return [] of JSON::Any unless message

      InputItem.from_completion_message(message).map(&.to_json_value)
    end
  end

  describe ResponsesCompletionModel do
    # Ported from `responses_api/stateless_replay_tests.rs`
    # (`output_message_phase_decodes_and_is_absent_by_default`).
    describe "output message phase (upstream #2269)" do
      it "decodes a message's phase, and omits an absent one from the wire" do
        phased = OutputMessage.from_json(%({
          "id":"msg_1","role":"assistant","status":"completed","content":[],"phase":"final_answer"
        }))
        phased.phase.should eq("final_answer")

        bare = OutputMessage.from_json(%({
          "id":"msg_1","role":"assistant","status":"completed","content":[]
        }))
        bare.phase.should be_nil
        JSON.parse(bare.to_json).as_h.has_key?("phase").should be_false
      end
    end

    describe "terminal restatements and item identity (upstream #2639)" do
      it "merges the terminal body's text when no delta delivered it" do
        response = ResponsesRestatementFixtures.folded([
          ResponsesRestatementFixtures.completed_with(1, [
            ResponsesRestatementFixtures.message("msg_body_1", "from body"),
          ]),
        ])

        ResponsesRestatementFixtures.texts(response).should eq(["from body"])
        response.message_id.should eq("msg_body_1")
      end

      it "does not duplicate a terminal restating text the deltas delivered" do
        item = ResponsesRestatementFixtures.message("msg_body_1", "from body")
        response = ResponsesRestatementFixtures.folded([
          ResponsesRestatementFixtures.text_delta("msg_body_1", 0, 0, 1, "from body"),
          ResponsesRestatementFixtures.completed_with(2, [item]),
        ])

        ResponsesRestatementFixtures.texts(response).should eq(["from body"])
      end

      it "never turns an unparseable restatement into a call" do
        truncated = %({"x":481)
        delta = JSON.parse({
          "type"            => "response.function_call_arguments.delta",
          "item_id"         => "fc_1",
          "output_index"    => 0,
          "sequence_number" => 1,
          "delta"           => truncated,
        }.to_json)
        done = ResponsesRestatementFixtures.item_done(0, 2, JSON.parse({
          "type"      => "function_call",
          "id"        => "fc_1",
          "call_id"   => "call_1",
          "name"      => "add",
          "arguments" => truncated,
          "status"    => "incomplete",
        }.to_json))

        [[delta, done], [done]].each do |variation|
          events = variation + [ResponsesRestatementFixtures.completed_with(3, [] of JSON::Any)]
          response = ResponsesRestatementFixtures.folded(events)
          response.choice.to_a.none?(&.kind.tool_call?).should be_true
        end
      end

      it "treats an empty item id as no identity at all" do
        response = ResponsesRestatementFixtures.folded([
          ResponsesRestatementFixtures.text_delta("", 0, 0, 1, "still text"),
          ResponsesRestatementFixtures.item_done(0, 2, ResponsesRestatementFixtures.message("", "", content: [] of JSON::Any)),
          ResponsesRestatementFixtures.completed_with(3, [] of JSON::Any),
        ])

        ResponsesRestatementFixtures.texts(response).should eq(["still text"])
      end

      it "decodes envelope-less reasoning followed by text" do
        reasoning = JSON.parse({
          "type"    => "reasoning",
          "id"      => "",
          "summary" => [JSON.parse(%({"type":"summary_text","text":"thinking, complete"}))],
          "status"  => "completed",
        }.to_json)

        response = ResponsesRestatementFixtures.folded([
          JSON.parse(%({"type":"response.reasoning_summary_text.delta","output_index":0,"summary_index":0,"sequence_number":1,"delta":"thinking"})),
          ResponsesRestatementFixtures.item_done(0, 2, reasoning),
          ResponsesRestatementFixtures.text_delta("msg_1", 1, 0, 3, "the answer"),
          ResponsesRestatementFixtures.completed_with(4, [] of JSON::Any),
        ])

        ResponsesRestatementFixtures.texts(response).should eq(["the answer"])
      end

      it "keeps a text's own id beside an empty message item" do
        commentary = ResponsesRestatementFixtures.message("msg_1", "Let me think.", "commentary")
        empty = ResponsesRestatementFixtures.message("msg_2", "", "final_answer", content: [] of JSON::Any)

        response = ResponsesRestatementFixtures.folded([
          ResponsesRestatementFixtures.item_added(0, 1, commentary),
          ResponsesRestatementFixtures.item_done(0, 2, commentary),
          ResponsesRestatementFixtures.item_added(1, 3, empty),
          ResponsesRestatementFixtures.item_done(1, 4, empty),
          ResponsesRestatementFixtures.completed_with(5, [commentary, empty]),
        ])

        text = response.choice.to_a.find(&.kind.text?)
        text.not_nil!.text.not_nil!.text.should eq("Let me think.")
        ResponsesRestatementFixtures.own_extras(text.try(&.text)).should eq(
          JSON.parse(%({"phase":"commentary","message_id":"msg_1"}))
        )
        response.message_id.should eq("msg_2")
      end

      it "replays each message once when a gateway renames every event's item" do
        commentary = ResponsesRestatementFixtures.message("msg", "Let me think.", "commentary")
        answer = ResponsesRestatementFixtures.message("msg", "Apple.", "final_answer")

        renamed = ->(item : JSON::Any, id : String) do
          fields = item.as_h.dup
          fields["id"] = JSON::Any.new(id)
          JSON.parse(fields.to_json)
        end

        replayed = ResponsesRestatementFixtures.wire_replayed([
          ResponsesRestatementFixtures.item_added(0, 1, renamed.call(commentary, "added_1")),
          ResponsesRestatementFixtures.text_delta("delta_1", 0, 0, 2, "Let "),
          ResponsesRestatementFixtures.text_delta("delta_2", 0, 0, 3, "me think."),
          ResponsesRestatementFixtures.item_done(0, 4, renamed.call(commentary, "done_1")),
          ResponsesRestatementFixtures.item_added(1, 5, renamed.call(answer, "added_2")),
          ResponsesRestatementFixtures.text_delta("delta_3", 1, 0, 6, "Apple."),
          ResponsesRestatementFixtures.item_done(1, 7, renamed.call(answer, "done_2")),
          # The terminal renames the items again and lists them in another
          # order; what `output_item.done` stated stands.
          ResponsesRestatementFixtures.completed_with(8, [
            renamed.call(answer, "final_2"),
            renamed.call(commentary, "final_1"),
          ]),
        ]).map do |item|
          {
            item["id"].as_s,
            item["phase"].as_s,
            item["content"].as_a.compact_map { |block| block["text"]?.try(&.as_s?) }.join,
          }
        end

        replayed.should eq([
          {"done_1", "commentary", "Let me think."},
          {"done_2", "final_answer", "Apple."},
        ])
      end

      it "attributes a relayed reply's reasoning to the upstream model's family" do
        reasoning = JSON.parse(%({
          "type":"reasoning","id":"rs_1","summary":[{"type":"summary_text","text":"thought"}],
          "status":"completed"
        }))
        # The terminal states the model that answered: a gateway relays the
        # upstream family's own reasoning.
        terminal = ResponsesRestatementFixtures.completed_with(2, [
          reasoning,
          ResponsesRestatementFixtures.message("msg_1", "answered"),
        ])
        terminal = JSON.parse(terminal.to_json.sub(%("gpt-5.3-codex"), %("anthropic/claude-4")))
        response = ResponsesRestatementFixtures.wire_folded(
          [ResponsesRestatementFixtures.item_done(0, 1, reasoning), terminal],
          dialect: Crig::Providers::OpenAI::Wire::Dialects::OPENROUTER,
          model: "anthropic/claude-4",
        )

        reasoning_part = response.choice.to_a.find(&.kind.reasoning?)
        reasoning_part.not_nil!.reasoning_issuer.not_nil!.name.should eq("anthropic")
      end

      it "carries equal extras for text the stream, a snapshot and the unary body state" do
        citation = JSON.parse(%({"type":"url_citation","start_index":0,"end_index":4,"url":"https://a.example"}))
        message = ResponsesRestatementFixtures.annotated_message("msg_1", "Rust is fast.", citation, "final_answer")
        body = ResponsesRestatementFixtures.completed_with(4, [message])["response"].to_json

        streamed = ResponsesFoldFixtures.model_folded_stream([
          ResponsesRestatementFixtures.item_added(0, 1, message),
          ResponsesRestatementFixtures.text_delta("msg_1", 0, 0, 2, "Rust is fast."),
          ResponsesRestatementFixtures.item_done(0, 3, message),
          ResponsesRestatementFixtures.completed_with(4, [message]),
        ])
        snapshot = ResponsesFoldFixtures.model_folded_stream([
          ResponsesRestatementFixtures.item_done(0, 1, message),
          ResponsesRestatementFixtures.completed_with(2, [message]),
        ])
        unary = ResponsesFoldFixtures.model_folded_unary(body)

        expected = ResponsesRestatementFixtures.own_extras(
          unary.choice.to_a.find(&.kind.text?).try(&.text)
        )
        expected.should eq(JSON.parse(
          %({"annotations":[{"type":"url_citation","start_index":0,"end_index":4,"url":"https://a.example"}],"phase":"final_answer"})
        ))

        {"streamed" => streamed, "snapshot only" => snapshot}.each do |label, response|
          ResponsesRestatementFixtures.own_extras(
            response.choice.to_a.find(&.kind.text?).try(&.text)
          ).should eq(expected), label
        end
      end

      it "keeps each message's phase by id when the envelope indices were repaired" do
        commentary = ResponsesRestatementFixtures.message("msg_1", "Let me think.", "commentary")
        answer = ResponsesRestatementFixtures.message("msg_2", "Apple.", "final_answer")

        strip = ->(event : JSON::Any) do
          fields = event.as_h.dup
          fields.delete("output_index")
          JSON.parse(fields.to_json)
        end

        [true, false].each do |with_added|
          events = [] of JSON::Any
          [{"Let me think.", commentary}, {"Apple.", answer}].each_with_index do |(text, item), index|
            index64 = index.to_i64
            item_id = item["id"].as_s
            events << ResponsesRestatementFixtures.item_added(index64, 3 * index64 + 1, item) if with_added
            events << ResponsesRestatementFixtures.text_delta(item_id, index64, 0, 3 * index64 + 2, text.as(String))
            events << ResponsesRestatementFixtures.item_done(index64, 3 * index64 + 3, item)
          end
          events << ResponsesRestatementFixtures.completed_with(7, [commentary, answer])

          facts = ResponsesRestatementFixtures.wire_replayed(
            events.map { |event| strip.call(event) }
          ).map do |item|
            {item["phase"].as_s, item["content"].as_a.compact_map { |block| block["text"]?.try(&.as_s?) }.join}
          end

          facts.should eq([
            {"commentary", "Let me think."},
            {"final_answer", "Apple."},
          ]), "with_added = #{with_added}"
        end
      end
    end
  end
end
