require "../spec_helper"

# The wire-agnostic restatement harness (upstream `test_utils/history.rs` and
# its `tests.rs` cells): a reply decoded whole and the same reply restated as a
# stream must fold into one assistant turn.
#
# The mock wire's frames are commands. A `whole` frame carries the reply's
# finished content, usage and response id in one document; the other frames
# restate the same turn as a stream (`reasoning`, `text`, `call`, `end`).
module HistoryFold
  # A command the mock wire's frames carry.
  struct Event
    enum Kind
      Whole
      Reasoning
      Text
      Call
      End
    end

    getter kind : Kind
    getter payload : JSON::Any

    def initialize(@kind : Kind, @payload : JSON::Any = JSON::Any.new(nil))
    end
  end

  # The writer type of the mock wire's decoder.
  alias Out = Crig::Wire::Out(
    Crig::Operation::Completion,
    Crig::Streaming::StreamEvent,
    Crig::Operation::Finish,
    Crig::Operation::Turn,
  )

  # Folds the mock wire's commands into one completion reply. A `whole` frame
  # writes its content and ends the reply; the command frames restate the same
  # turn the way a provider streams it.
  class Decoder < Crig::Wire::Decoder(
    Crig::Operation::Completion,
    Event,
    Crig::HttpClient::WireFrame,
    Out,
  )
    def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(Event)
      command = JSON.parse(frame.as_str)
      event = if whole = command["whole"]?
                Event.new(Event::Kind::Whole, whole)
              elsif text = command["text"]?
                Event.new(Event::Kind::Text, text)
              elsif reasoning = command["reasoning"]?
                Event.new(Event::Kind::Reasoning, reasoning)
              elsif call = command["call"]?
                Event.new(Event::Kind::Call, call)
              elsif ending = command["end"]?
                Event.new(Event::Kind::End, ending)
              else
                raise "unknown history-spec command: #{frame.as_str}"
              end
      Crig::Wire::WireEvent(Event).known(event)
    end

    def decode(event : Event, writer : Out) : Crig::Wire::Flow
      case event.kind
      in .whole?
        event.payload["content"].as_a.each do |item|
          writer.content(Crig::Completion::AssistantContent.from_json(item.to_json))
        end
        return writer.end(finish(event.payload))
      in .reasoning?
        index = writer.fresh_index
        writer.open(index, Crig::Operation::Block.reasoning, JSON::Any.new(nil))
        writer.push(index, event.payload.as_s)
        writer.finish(index)
      in .text?
        index = writer.fresh_index
        writer.open(index, Crig::Operation::Block.text, JSON::Any.new(nil))
        writer.push(index, event.payload.as_s)
        writer.finish(index)
      in .call?
        call = event.payload
        writer.content(Crig::Completion::AssistantContent.tool_call(
          call["id"].as_s,
          call["name"].as_s,
          call["arguments"]))
      in .end?
        return writer.end(finish(event.payload))
      end
      Crig::Wire::Flow::More
    end

    private def finish(payload : JSON::Any) : Crig::Operation::Finish
      usage = payload["usage"]?
      Crig::Operation::Finish.new(
        usage: usage ? Crig::Completion::Usage.from_json(usage.to_json) : Crig::Completion::Usage.new,
        reason: Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop),
        response_id: payload["response_id"]?.try(&.as_s?),
      )
    end
  end

  # The mock wire those frames belong to.
  class Wire
    alias Op = Crig::Operation::Completion

    def describe : Crig::Wire::Descriptor
      Crig::Wire::Descriptor.new("history-spec")
    end

    def decoder : Decoder
      Decoder.new
    end
  end

  # A whole reply's frame.
  def self.whole(content : Array(Crig::Completion::AssistantContent)) : String
    {"whole" => {"content" => content}}.to_json
  end

  def self.reasoning(text : String) : String
    {"reasoning" => text}.to_json
  end

  def self.text(text : String) : String
    {"text" => text}.to_json
  end

  def self.call(id : String, name : String, arguments : String = "{}") : String
    {"call" => {"id" => id, "name" => name, "arguments" => JSON.parse(arguments)}}.to_json
  end

  def self.finish(usage : Crig::Completion::Usage = Crig::Completion::Usage.new) : String
    {"end" => {"usage" => JSON.parse(usage.to_json)}}.to_json
  end

  # The response `frames` fold into through the mock wire's decoder, as one
  # reply in `mode`, without a transport (upstream `history::decode`).
  def self.decode(frames : Array(String), mode : Crig::Wire::Mode) : Crig::Completion::CompletionResponse(JSON::Any)
    wire = Wire.new
    describe = wire.describe
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("restate")])
    fold = Crig::Operation::Completion.new.fold(request, Crig::Wire::Call.new(describe, mode))
    Crig::Driver.decode_frames(
      wire,
      fold,
      frames.map { |frame| Crig::HttpClient::WireFrame.text(frame) },
      Crig::Wire::Reply.new(provider: describe.name),
    )
  end

  # Asserts a reply decoded whole and the same reply restated as a stream fold
  # into the same assistant turn: the same blocks in the same order, the same
  # origin and stop. Each decode issues its own ids for calls the wire sent
  # without one, so rig-issued ids are compared by position.
  def self.assert_restated_agrees(whole : Array(String), streamed : Array(String)) : Nil
    unary = decode(whole, Crig::Wire::Mode::Unary)
    stream = decode(streamed, Crig::Wire::Mode::Streaming)
    (unary.message.try { |turn| numbered(turn.to_json) })
      .should eq(stream.message.try { |turn| numbered(turn.to_json) }),
        "a whole reply and its restatement as a stream fold into the same turn"
  end

  # `turn` with each rig-issued call id replaced by its position, and the
  # fingerprints that cover those ids left out.
  private def self.numbered(turn : String) : String?
    copy = JSON.parse(turn)
    counter = [0]
    number(copy, counter)
    copy.to_json
  end

  private def self.number(value : JSON::Any, counter : Array(Int32)) : Nil
    case raw = value.raw
    when Hash
      raw.delete("fingerprint")
      if raw.has_key?("local")
        raw["local"] = JSON::Any.new(counter[0].to_i64)
        counter[0] += 1
      end
      raw.each_value { |entry| number(entry, counter) }
    when Array
      raw.each { |entry| number(entry, counter) }
    end
  end
end
