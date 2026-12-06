require "../../../../support/ollama_native"

describe "pinned Ollama recorded reply corpus" do
  root = File.join(__DIR__, "../../../../../vendor/rig/crates/rig-cassette/fixtures/cassettes")
  files = Dir.glob("#{root}/ollama/**/*.yaml").reject { |path| File.basename(path).starts_with?(".") }.sort
  it "inventories every pinned daemon recording" do
    files.size.should eq(26)
  end

  files.each do |path|
    name = path.lchop("#{root}/").rchop(".yaml")
    recording = Crig::Cassette.load(name)
    chat = recording.interactions.select { |interaction| {"/api/chat", "/v1/chat/completions"}.includes?(interaction.request.path) }
    next if chat.empty?
    it "decodes #{name} on its recorded API and saves native history" do
      chat.each do |interaction|
        next unless interaction.response.status == 200
        input = JSON.parse(interaction.request.body || "{}")
        model = input["model"]?.try(&.as_s?) || OllamaNative::MODEL
        framing = RawParity.framing(interaction.response)
        frames = framing.split(interaction.response.body.to_slice)
        config = Crig::Providers::Ollama::OllamaConfig.new
        native = interaction.request.path == "/api/chat"
        response = if native
                     driver = Crig::Driver::Model.new(config.native_completion(model), WireSpecStreamTransport.new(frames))
                     framing.whole? ? driver.call(OllamaNative.request) : driver.stream(OllamaNative.request).finish
                   else
                     driver = Crig::Driver::Model.new(config.completion(model), WireSpecStreamTransport.new(frames))
                     framing.whole? ? driver.call(OllamaNative.request) : driver.stream(OllamaNative.request).finish
                   end
        response.origin.provider.should eq("ollama")
        response.origin.api.as_str.should eq(native ? "ollama.chat" : "openai.chat")
        response.stop.failure?.should be_false
        response.choice.should_not be_empty
        saved = Crig::Completion::Message.from_json((response.message || raise "message").to_json)
        saved.origin.should eq(response.origin)
        saved.content.to_a.map(&.as(Crig::Completion::AssistantContent)).should eq(response.choice)
        if native
          tools = response.tool_calls.map { |call| OllamaNative.tool(call.function.name) }
          request = Crig::Completion::Request::CompletionRequest.new(chat_history: [Crig::Completion::Message.user("q"), saved, Crig::Completion::Message.user("next")], tools: tools)
          sent = OllamaNative.sent(request, config.native_completion(model))
          response.tool_calls.each do |call|
            item = sent["messages"][1]["tool_calls"].as_a.find { |entry| entry["function"]["name"].as_s == call.function.name.to_s } || raise "call lost"
            item["function"]["arguments"].should eq(call.function.arguments_value)
          end
        end
      end
    end
  end
end
