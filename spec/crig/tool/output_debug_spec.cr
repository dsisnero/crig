require "../../spec_helper"

# Ported from `tool/output/debug_tests.rs` (upstream #2589).
describe Crig::Tool::ToolOutput do
  it "reports its shape without tool content" do
    output = Crig::Tool::ToolOutput.content(
      Crig::OneOrMany(Crig::Completion::ToolResultContent).many([
        Crig::Completion::ToolResultContent.text("Bearer secret-tool-output"),
        Crig::Completion::ToolResultContent.json(JSON.parse(%({"credential":"secret-json-output"}))),
        Crig::Completion::ToolResultContent.image_base64("secret-image-output", Crig::Completion::ImageMediaType::PNG, nil),
      ])
    )

    debug = output.inspect
    debug.should contain("content_count: 3")
    debug.should contain("text")
    debug.should contain("json")
    debug.should contain("image")
    ["secret-tool-output", "secret-json-output", "secret-image-output"].each do |secret|
      debug.should_not contain(secret)
    end
  end
end
