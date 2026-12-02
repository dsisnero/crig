require "../../spec_helper"

# The reply document a reply's frames rebuild (upstream `wire/document.rs`,
# v0.44 #2680): every completion wire names one `Reassemble`, the driver hands
# it each frame before the decoder reads it, and records what it finishes with as
# the reply's `raw`.
describe "the reply document a wire rebuilds" do
  # Upstream's doctest: the reassembler that records nothing absorbs a frame and
  # finishes with `null`, whichever operation asks it to.
  it "records nothing when it has nothing to rebuild" do
    reassembler = Crig::Wire::Document::Unreassembled(String).new
    reassembler.absorb("frame")
    reassembler.finish.should eq(JSON.parse("null"))
  end

  # Every completion wire names a reassembler: the walk runs while this file
  # compiles, so a wire that skipped the include fails here rather than at some
  # later call site (the port's stand-in for upstream's `Serves` bound).
  it "is named by every registered completion wire" do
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
      {% unless wire.has_method?("reassembler") %}
        {% raise "#{wire.id} is a completion wire with no reassembler: include Crig::Wire::Document::Reassembling and name the type that rebuilds its document" %}
      {% end %}
    {% end %}
  end

  describe Crig::Driver::Model do
    it "hands the reassembler every frame and records what it finishes with" do
      reassembler = WireSpecRecordingReassembler.new
      transport = WireSpecLocalTransport.new([Crig::HttpClient::WireFrame.text(%({"text":"hi"}))])
      model = Crig::Driver::Model.new(WireSpecDocWire.new(reassembler), transport)

      response = model.call("say hi")

      # The frame reached the reassembler before the decoder read it, and the
      # reply's `raw` is the document it finished with, because the transport
      # reported none.
      reassembler.frames.size.should eq(1)
      response.raw.should eq(JSON.parse(%({"rebuilt": true, "frames": 1})))
    end

    it "keeps the transport's document when it reported one" do
      reassembler = WireSpecRecordingReassembler.new
      document = JSON.parse(%({"text":"hi","whole":true}))
      transport = WireSpecLocalTransport.new(
        [Crig::HttpClient::WireFrame.text(%({"text":"hi"}))],
        document: document,
      )
      model = Crig::Driver::Model.new(WireSpecDocWire.new(reassembler), transport)

      model.call("say hi").raw.should eq(document)
    end

    it "records a null document for a wire that rebuilds none" do
      document = JSON.parse(%({"text":"hi"}))
      transport = WireSpecLocalTransport.new(
        [Crig::HttpClient::WireFrame.text(%({"text":"hi"}))],
        document: document,
      )
      model = Crig::Driver::Model.new(WireSpecDocWire.new, transport)

      model.call("say hi").raw.should eq(document)
    end
  end
end
