require "../../../spec_helper"

# Ported from `providers/openai/wire/dto/tests.rs` (upstream #2617).
private def fragment(id : String?, name : String?, arguments : String?) : Crig::Providers::OpenAI::Chat::Streaming::ToolCall
  Crig::Providers::OpenAI::Chat::Streaming::ToolCall.new(
    0,
    id,
    Crig::Providers::OpenAI::Chat::Streaming::Function.new(name, arguments),
  )
end

describe "OpenAI Chat::Streaming::ToolCall eviction (v0.43)" do
  it "tells a second call at one index apart by id and opening shape" do
    # A new id under a different name is a different call.
    fragment("call_b", "get_time", nil).evicts?("call_a", "get_weather").should be_true
    # A new id re-announcing the same name with no arguments opens a second call.
    fragment("call_b", "get_weather", nil).evicts?("call_a", "get_weather").should be_true
    # A same-named fragment carrying arguments continues the open call.
    fragment("call_b", "get_weather", %({"city":)).evicts?("call_a", "get_weather").should be_false
    # The same id is the same call, whatever the name says.
    fragment("call_a", "get_time", nil).evicts?("call_a", "get_weather").should be_false
    # An id-less fragment carries no evidence of a second call.
    fragment(nil, "get_time", nil).evicts?("call_a", "get_weather").should be_false
    # An id-less slot has no id to differ from.
    fragment("call_b", "get_time", nil).evicts?("", "").should be_false
  end
end
