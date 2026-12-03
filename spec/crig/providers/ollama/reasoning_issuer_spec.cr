require "../../../support/ollama_native"

describe "Ollama reasoning provenance replaces issuer-only replay" do
  it "seals actual native thinking to its API/provider/model and replays it" do
    response = OllamaNative.decode([OllamaNative.whole(JSON.parse(%({"thinking":"step","content":"answer"})))])
    response.origin.api.as_str.should eq("ollama.chat")
    response.origin.provider.should eq("ollama")
    response.origin.model.should eq(OllamaNative::MODEL)
    request = OllamaNative.request
    request.chat_history << (response.message || raise "message")
    OllamaNative.sent(request)["messages"][1]["thinking"].as_s.should eq("step")
    foreign = OllamaNative.sent(request, OllamaNative.wire("other"))["messages"][1]
    foreign.as_h.has_key?("thinking").should be_false
    foreign["content"].as_s.should contain("step")
  end
end
