require "../../spec_helper"

# Every completion wire answers for each generation option (upstream's
# `ReplayTarget::map_options`, v0.44 #2750). Upstream states the guarantee in the
# trait: no default, so a wire that omits the method does not compile. Crystal
# states it with `abstract def` in `Options::Mapper`, which fails an includer that
# does not answer.
#
# This walk pins the registered list, so a new completion wire cannot skip the
# include: it is checked while this file compiles.
{% for wire in [
                 Crig::Providers::Anthropic::Wire::Messages,
                 Crig::Providers::Cohere::CohereChat,
                 Crig::Providers::Cohere::NativeChat,
                 Crig::Providers::Gemini::Wire::GenerateContent,
                 Crig::Providers::Gemini::Interactions::Wire::Interactions,
                 Crig::Providers::Gemini::Interactions::Wire::InteractionResume,
                 Crig::Providers::Ollama::Wire::Chat,
                 Crig::Providers::OpenAI::Responses,
                 Crig::Providers::OpenAI::Wire::Chat::ChatWire,
                 Crig::Providers::OpenAI::Wire::OpenAiWire,
               ] %}
  {% unless wire.has_method?("map_options") %}
    {% raise "#{wire.id} is a completion wire with no map_options answer: include Crig::Completion::Options::Mapper and answer every option" %}
  {% end %}
{% end %}

private def option_mapper_request : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user("hi")],
  )
end

describe "a completion wire's option answers (v0.44 #2750)" do
  # The baseline a wire answers before its provider phase maps the options: a set
  # option is refused by name, an unset one answers nothing, so a request that
  # sets no option is unaffected and no option disappears silently.
  it "refuses a set option by name and leaves an unset one alone" do
    wire = OptionMapperSpecWire.new
    request = option_mapper_request

    wire.map_options(request, Crig::Completion::Options::OptionFields.new).slots.each do |(_, mapping)|
      mapping.nothing?.should be_true
    end

    set = Crig::Completion::Options::OptionFields.new(
      reasoning: Crig::Completion::Options::Reasoning.effort(Crig::Completion::Options::Effort::High),
      top_p: 0.5,
      stop: ["END"],
    )
    map = wire.map_options(request, set)
    reasoning = map.slots.to_h["reasoning"]
    reasoning.kind.should eq(Crig::Completion::Options::Mapping::Kind::Unsupported)
    reasoning.reason.should eq("spec wire does not map `reasoning`")
    map.slots.to_h["top_p"].reason.should eq("spec wire does not map `top_p`")
    map.slots.to_h["stop"].reason.should eq("spec wire does not map `stop`")
    map.slots.to_h["cache"].nothing?.should be_true
  end
end

# A wire the walk above cannot construct: the registered wires need a provider
# config, so their answer is checked while compiling, and this one exercises the
# baseline answer at runtime.
private class OptionMapperSpecWire
  include Crig::Completion::Options::Mapper

  def describe : Crig::Wire::Descriptor
    Crig::Wire::Descriptor.new("spec wire")
  end

  def map_options(
    request : Crig::Completion::Request::CompletionRequest,
    fields : Crig::Completion::Options::OptionFields,
  ) : Crig::Completion::Options::OptionMap
    refuse_unmapped_options(fields, describe.name)
  end
end
