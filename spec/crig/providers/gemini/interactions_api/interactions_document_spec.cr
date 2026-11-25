require "../../../../spec_helper"
require "../../../../support/gemini_interactions"

# The interaction resource a streamed Interactions reply adds up to (upstream
# `providers/gemini/interactions_api/streaming/document.rs`): a streamed
# reply's `raw` is the resource a unary reply's body is, its `steps` included,
# which `interaction.completed` leaves out.
#
# Built here, not recorded: no committed recording answers one interaction both
# unary and streamed, so the rules are pinned on events shaped as the corpus
# records them (upstream's `document/tests.rs` says the same).
private alias InteractionsDocument = Crig::Providers::Gemini::Interactions::InteractionsDocument

private def interactions_frame(event : JSON::Any) : Crig::HttpClient::WireFrame
  Crig::HttpClient::WireFrame.text(event.to_json)
end

# The document `events` add up to.
private def interactions_folded(events : Array(JSON::Any)) : JSON::Any
  document = InteractionsDocument.new
  events.each { |event| document.absorb(interactions_frame(event)) }
  document.finish
end

private def interactions_created : JSON::Any
  JSON.parse(<<-JSON)
    {"event_type":"interaction.created","interaction":{
      "id":"v1_a","model":"gemini-2.5-flash","object":"interaction","status":"in_progress"}}
    JSON
end

private def interactions_start(index : Int64, step : JSON::Any) : JSON::Any
  JSON.parse(%({"event_type":"step.start","index":#{index},"step":#{step.to_json}}))
end

private def interactions_delta(index : Int64, delta : JSON::Any) : JSON::Any
  JSON.parse(%({"event_type":"step.delta","index":#{index},"delta":#{delta.to_json}}))
end

private def interactions_stop(index : Int64) : JSON::Any
  JSON.parse(%({"event_type":"step.stop","index":#{index}}))
end

private def interactions_completed(status : String) : JSON::Any
  JSON.parse(<<-JSON)
    {"event_type":"interaction.completed","interaction":{
      "created":"1970-01-01T00:00:00Z","id":"v1_a","model":"gemini-2.5-flash",
      "object":"interaction","service_tier":"standard","status":"#{status}",
      "updated":"1970-01-01T00:00:00Z",
      "usage":{"total_input_tokens":12,"total_output_tokens":1}}}
    JSON
end

# A turn that plans, then answers, as the stream states it.
private def interactions_planned_answer : Array(JSON::Any)
  [
    interactions_created,
    JSON.parse(
      %({"event_type":"interaction.status_update","interaction_id":"v1_a",
         "status":"in_progress"})),
    interactions_start(0, JSON.parse(%({"type":"thought"}))),
    interactions_delta(0, JSON.parse(
      %({"type":"thought_summary","content":{"type":"text","text":"**Plan**\\n"}}))),
    interactions_delta(0, JSON.parse(
      %({"type":"thought_summary","content":{"type":"text","text":"Say it."}}))),
    interactions_delta(0, JSON.parse(%({"type":"thought_signature","signature":"sig"}))),
    interactions_stop(0),
    interactions_start(1, JSON.parse(%({"type":"model_output"}))),
    interactions_delta(1, JSON.parse(%({"type":"text","text":"capt"}))),
    interactions_delta(1, JSON.parse(%({"type":"text","text":"ured"}))),
    interactions_stop(1),
    interactions_completed("completed"),
    JSON.parse(%("[DONE]")),
  ]
end

# The resource the turn above is a stream of.
private def interactions_planned_answer_unary : JSON::Any
  JSON.parse(<<-JSON)
    {"id":"v1_a","model":"gemini-2.5-flash","object":"interaction","status":"completed",
     "created":"1970-01-01T00:00:00Z","service_tier":"standard",
     "updated":"1970-01-01T00:00:00Z",
     "usage":{"total_input_tokens":12,"total_output_tokens":1},
     "steps":[
       {"type":"thought","summary":[{"type":"text","text":"**Plan**\\nSay it."}],
        "signature":"sig"},
       {"type":"model_output","content":[{"type":"text","text":"captured"}]}]}
    JSON
end

describe Crig::Providers::Gemini::Interactions::InteractionsDocument do
  it "rebuilds the interaction a text answer states" do
    interactions_folded(interactions_planned_answer)
      .should eq(interactions_planned_answer_unary)
  end

  # Annotations a `text_annotation_delta` streams join the text item they cite:
  # the wire's typed vocabulary does not model that delta kind yet (registered
  # in Phase 9), and the document still records it, as upstream's does.
  it "keeps the annotations a text delta streams after its text" do
    citations = JSON.parse(
      %([{"type":"url_citation","url":"https://example.com","title":"example.com",
          "start_index":0,"end_index":5}]))
    document = interactions_folded([
      interactions_start(0, JSON.parse(%({"type":"model_output"}))),
      interactions_delta(0, JSON.parse(%({"type":"text","text":"Europe"}))),
      interactions_delta(0, JSON.parse(
        %({"type":"text_annotation_delta","annotations":#{citations.to_json}}))),
      interactions_stop(0),
    ])

    document["steps"].should eq(JSON.parse(<<-JSON))
      [{"type":"model_output","content":[
        {"type":"text","text":"Europe","annotations":#{citations.to_json}}]}]
      JSON
  end

  it "turns streamed arguments into the call's arguments" do
    document = interactions_folded([
      interactions_created,
      interactions_start(0, JSON.parse(
        %({"type":"function_call","id":"c1","name":"add","arguments":{}}))),
      interactions_delta(0, JSON.parse(
        %({"type":"arguments_delta","arguments":"{\\"y\\":25,"}))),
      interactions_delta(0, JSON.parse(
        %({"type":"arguments_delta","arguments":"\\"x\\":17}"}))),
      interactions_stop(0),
      interactions_completed("requires_action"),
    ])

    document["steps"].should eq(JSON.parse(<<-JSON))
      [{"type":"function_call","id":"c1","name":"add","arguments":{"y":25,"x":17}}]
      JSON
    document["status"].should eq(JSON.parse(%("requires_action")))
  end

  # A resumed stream can join a step after its start.
  it "opens the step a delta implies when no start stated it" do
    document = interactions_folded([
      interactions_delta(0, JSON.parse(%({"type":"thought_signature","signature":"sig"}))),
      interactions_delta(1, JSON.parse(%({"type":"text","text":"42"}))),
      interactions_delta(1, JSON.parse(
        %({"type":"image","mime_type":"image/png","data":"AA=="}))),
    ])

    document["steps"].should eq(JSON.parse(<<-JSON))
      [{"type":"thought","signature":"sig"},
       {"type":"model_output","content":[
         {"type":"text","text":"42"},
         {"type":"image","mime_type":"image/png","data":"AA=="}]}]
      JSON
  end

  # `interaction.completed` states no steps when the stream rebuilt them, and
  # the steps it does state are the resource's own.
  it "keeps the steps the completed interaction states" do
    stated = JSON.parse(
      %([{"type":"model_output","content":[{"type":"text","text":"whole"}]}]))
    last = interactions_completed("completed")
    last.as_h["interaction"].as_h["steps"] = stated

    document = interactions_folded([
      interactions_start(0, JSON.parse(%({"type":"model_output"}))),
      interactions_delta(0, JSON.parse(%({"type":"text","text":"part"}))),
      last,
    ])

    document["steps"].should eq(stated)
  end

  it "keeps a whole interaction frame as the document" do
    whole = JSON.parse(%({"id":"v1_a","status":"completed","steps":[],"unknown":true}))

    interactions_folded([whole]).should eq(whole)
  end

  # A delta that does not parse leaves the arguments its start announced, and a
  # reply that stated no resource is `null`.
  it "keeps what arrived of a cut stream, and no document for an empty one" do
    document = interactions_folded([
      interactions_created,
      interactions_start(0, JSON.parse(%({"type":"model_output"}))),
      interactions_delta(0, JSON.parse(%({"type":"text","text":"par"}))),
    ])
    document["status"].should eq(JSON.parse(%("in_progress")))
    document["steps"][0]["content"][0]["text"].should eq(JSON.parse(%("par")))

    interactions_folded([
      interactions_start(0, JSON.parse(
        %({"type":"function_call","id":"c1","name":"add","arguments":{"x":7}}))),
      interactions_delta(0, JSON.parse(
        %({"type":"arguments_delta","arguments":"{\\"x\\": "}))),
      interactions_stop(0),
    ])["steps"][0]["arguments"].should eq(JSON.parse(%({"x":7})))

    InteractionsDocument.new.finish.should eq(JSON.parse("null"))
    interactions_folded([JSON.parse(%("[DONE]"))]).should eq(JSON.parse("null"))
  end

  # The streamed reply's `raw` is the resource a unary reply's body is.
  it "streams the resource a unary reply states" do
    unary = interactions_planned_answer_unary
    streamed = gemini_interactions_stream(
      interactions_planned_answer.map(&.to_json),
      "gemini-2.5-flash",
    )
    buffered = gemini_interactions_unary(unary.to_json, "gemini-2.5-flash")

    streamed.raw_response.should eq(buffered.raw_response)
    streamed.raw_response.should eq(unary)
    streamed.response_id.should eq("v1_a")
  end
end
