require "../../../../support/anthropic_native"

describe "pinned Anthropic Messages recording corpus" do
  root = File.join(__DIR__, "../../../../../vendor/rig/crates/rig-cassette/fixtures/cassettes")
  files = Dir.glob("#{root}/anthropic/**/*.yaml").reject { |path| File.basename(path).starts_with?(".") }.sort
  it "inventories every pinned Anthropic recording" do
    files.size.should eq(187)
  end

  files.each do |path|
    name = path.lchop("#{root}/").rchop(".yaml")
    recording = Crig::Cassette.load(name)
    messages = recording.interactions.select { |interaction| interaction.request.path.ends_with?("/messages") }
    next if messages.empty?
    it "decodes #{name} on the native Messages driver and stores the result" do
      messages.each do |interaction|
        next unless interaction.response.status == 200
        input = JSON.parse(interaction.request.body || "{}")
        model = input["model"]?.try(&.as_s?) || AnthropicNative::MODEL
        framing = RawParity.framing(interaction.response)
        frames = framing.split(interaction.response.body.to_slice)
        wire = AnthropicNative.wire(model)
        driver = Crig::Driver::Model.new(wire, WireSpecStreamTransport.new(frames))
        response = framing.whole? ? driver.call(AnthropicNative.request) : driver.stream(AnthropicNative.request).finish
        response.origin.provider.should eq("anthropic")
        response.origin.api.as_str.should eq("anthropic.messages")
        if response.choice.empty?
          response.message.should be_nil
          %w[stop end_turn stop_sequence].should contain(response.raw["stop_reason"].as_s)
          next
        end
        saved = Crig::Completion::Message.from_json(response.message.not_nil!.to_json)
        saved.origin.should eq(response.origin)
        saved.content.to_a.map(&.as(Crig::Completion::AssistantContent)).should eq(response.choice)
        response.choice.each do |block|
          if native = block.native_item
            native.as_h?.should_not be_nil
          end
        end
      end
    end
  end
end
