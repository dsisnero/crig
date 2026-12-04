require "../../../../support/gemini_interactions_native"

describe "pinned Gemini Interactions recording corpus" do
  root = File.join(__DIR__, "../../../../../vendor/rig/crates/rig-cassette/fixtures/cassettes")
  files = Dir.glob("#{root}/gemini/**/*.yaml").reject { |path| File.basename(path).starts_with?(".") }.sort
  applicable = 0
  files.each do |path|
    name = path.lchop("#{root}/").rchop(".yaml")
    recording = Crig::Cassette.load(name)
    interactions = recording.interactions.select { |interaction| interaction.request.path.includes?("/interactions") }
    next if interactions.empty?
    applicable += 1
    it "decodes and persists #{name}" do
      interactions.each do |interaction|
        next unless interaction.response.status == 200
        next if interaction.request.method == "DELETE" # Resource deletion is not a completion reply.
        framing = RawParity.framing(interaction.response)
        frames = framing.split(interaction.response.body.to_slice)
        driver = Crig::Driver::Model.new(GeminiInteractionsNative.wire, WireSpecStreamTransport.new(frames))
        response = framing.whole? ? driver.call(GeminiInteractionsNative.request) : driver.stream(GeminiInteractionsNative.request).finish
        response.origin.api.as_str.should eq("gemini.interactions")
        response.raw.as_h?.should_not be_nil
        unless response.choice.empty?
          saved = GeminiInteractionsNative::C::Message.from_json(response.message.not_nil!.to_json)
          saved.origin.should eq(response.origin)
          saved.content.to_a.map(&.as(GeminiInteractionsNative::C::AssistantContent)).should eq(response.choice)
        end
      end
    end
  end
  it "inventories all 108 Gemini recordings and every applicable Interactions recording" do
    files.size.should eq(108)
    applicable.should eq(13)
  end
end
