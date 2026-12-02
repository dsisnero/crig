require "../spec_helper"
require "../support/driver_adoption"

private def runtime_manual_turn_sites(source : String) : Array(Int32)
  DriverAdoption.nodes(source).compact_map do |node|
    next unless node.is_a?(Crystal::Call)
    receiver = node.obj.try(&.to_s) || ""
    manual = node.name == "new" && receiver.ends_with?("AssistantMessage")
    if receiver.ends_with?("Message")
      manual ||= node.name == "new" && node.args.first?.try(&.to_s.includes?("Assistant"))
      if node.name == "assistant"
        head = node.args.first?.try(&.to_s) || ""
        manual ||= !(head.includes?(".head") || head.includes?(".continued(") || head.includes?(".with_content("))
      end
    end
    node.location.try(&.line_number) if manual
  end
end

describe "runtime_turns_come_from_folds (pinned driver_adoption.rs)" do
  it "rejects direct assistant construction without matching literals or comments" do
    runtime_manual_turn_sites(%(AssistantMessage.new(content)\n)).should eq([1])
    runtime_manual_turn_sites(%(Completion::Message.new(Completion::Message::Role::Assistant, content)\n)).should eq([1])
    runtime_manual_turn_sites(%(Completion::Message.assistant(text)\n)).should eq([1])
    runtime_manual_turn_sites(%(# AssistantMessage.new(content)\ns = "AssistantMessage.new(content)"\nMessage.assistant(response.head.with_content(content))\n)).should be_empty
  end

  it "walks every shipped runtime file and requires response or continuation heads" do
    files = Dir.glob("#{__DIR__}/../../src/crig/agent/**/*.cr").reject { |path| File.basename(path).starts_with?(".") }
    files.any?(&.ends_with?("run/streamed.cr")).should be_true
    files.any?(&.ends_with?("run/streamed_driver.cr")).should be_true
    offenders = files.flat_map do |path|
      runtime_manual_turn_sites(File.read(path)).map { |line| "#{path}:#{line}" }
    end
    offenders.should be_empty
  end
end
