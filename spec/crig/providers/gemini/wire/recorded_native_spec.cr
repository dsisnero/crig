require "../../../../support/gemini_native"

describe "pinned Gemini GenerateContent recording corpus" do
  root = File.join(__DIR__, "../../../../../vendor/rig/crates/rig-cassette/fixtures/cassettes")
  files = Dir.glob("#{root}/gemini/**/*.yaml").reject { |path| File.basename(path).starts_with?(".") }.sort
  it "inventories every pinned Gemini recording" do
    files.size.should eq(108)
  end

  files.each do |path|
    name = path.lchop("#{root}/").rchop(".yaml")
    recording = Crig::Cassette.load(name)
    generate = recording.interactions.select { |interaction| interaction.request.path.matches?(/:(?:streamGenerateContent|generateContent)\z/) }
    next if generate.empty?
    it "decodes #{name} on GenerateContent and stores native output" do
      generate.each do |interaction|
        next unless interaction.response.status == 200
        model = interaction.request.path.split("/models/").last.split(':').first
        wire = GeminiNative.wire(model)
        framing = RawParity.framing(interaction.response)
        frames = framing.split(interaction.response.body.to_slice)
        driver = Crig::Driver::Model.new(wire, WireSpecStreamTransport.new(frames))
        response = framing.whole? ? driver.call(GeminiNative.request) : driver.stream(GeminiNative.request).finish
        response.origin.api.as_str.should eq("gemini.generate_content")
        response.origin.provider.should eq("gcp.gemini")
        if response.choice.empty?
          response.message.should be_nil
        else
          saved = Crig::Completion::Message.from_json(response.message.not_nil!.to_json)
          saved.origin.should eq(response.origin)
          saved.content.to_a.map(&.as(Crig::Completion::AssistantContent)).should eq(response.choice)
        end
        response.raw.as_h?.should_not be_nil
      end
    end
  end
end
