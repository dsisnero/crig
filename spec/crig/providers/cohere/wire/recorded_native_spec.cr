require "../../../../support/cohere_native"

# Every surviving Cohere chat cassette is decoded through its configured route.
# Native replay is also checked against the original stored provider items.
describe "pinned Cohere recorded acceptance corpus" do
  root = File.join(__DIR__, "../../../../../vendor/rig/crates/rig-cassette/fixtures/cassettes")
  files = Dir.glob("#{root}/cohere/**/*.yaml").reject { |path| File.basename(path).starts_with?(".") }.sort
  it "includes every pinned Cohere recording" do
    files.size.should eq(23)
  end

  chat_files = files.reject { |path| Crig::Cassette::Recording.load(path).interactions.all? { |interaction| interaction.request.path == "/v1/embed" } }
  it "includes every applicable chat recording and leaves embedding coverage with its own wires" do
    chat_files.size.should eq(19)
  end

  chat_files.each do |path|
    name = path.lchop("#{root}/").rchop(".yaml")
    it "decodes #{name} on its recorded API and retains native replay items" do
      recording = Crig::Cassette.load(name)
      recording.interactions.each do |interaction|
        if interaction.response.status != 200
          error = Crig::ProviderError.from_http_response(interaction.response.status, interaction.response.body)
          error.provider_response_status.should eq(interaction.response.status)
          error.provider_response_body.should eq(interaction.response.body)
          next
        end
        input = JSON.parse(interaction.request.body || "{}")
        model = input["model"]?.try(&.as_s?) || CohereNative::MODEL
        route = interaction.request.path == "/v2/chat" ? CohereNative::W::ChatRoute::Native : CohereNative::W::ChatRoute::Compatibility
        wire = CohereNative::W::CohereConfig.new("key").completion(model).with_route(route)
        framing = RawParity.framing(interaction.response)
        frames = framing.split(interaction.response.body.to_slice)
        request = CohereNative.request
        driver = Crig::Driver::Model.new(wire, WireSpecStreamTransport.new(frames))
        response = framing.whole? ? driver.call(request) : driver.stream(request).finish
        response.origin.provider.should eq("cohere")
        response.origin.api.as_str.should eq(route.native? ? "cohere.chat" : "openai.chat")
        response.stop.failure?.should be_false
        response.choice.should_not be_empty
        if route.native?
          saved = Crig::Completion::Message.from_json((response.message || raise "message").to_json)
          saved.origin.should eq(response.origin)
          saved.content.to_a.map(&.as(Crig::Completion::AssistantContent)).should eq(response.choice)
          target = wire.native_api.replay_target
          history = [saved]
          ids = Crig::Providers::Internal::WireIds.for_target(history, target, model)
          encoded = Crig::Providers::Cohere::Wire::NativeAssistant.encode((saved.assistant_turn || raise "turn"), target, ids)
          encoded.should_not be_nil
          response.choice.each do |part|
            if call = part.tool_call
              encoded.as(JSON::Any)["tool_calls"].as_a.any? { |item| item["id"].as_s == ids.spell(call.id) }.should be_true
            elsif part.kind.text? && (native = part.native_item)
              item = native.as_h.dup
              item.delete("citations")
              encoded.as(JSON::Any)["content"].as_a.should contain(JSON::Any.new(item))
            end
          end
        end
      end
    end
  end
end
