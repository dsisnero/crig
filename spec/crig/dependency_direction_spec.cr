require "../spec_helper"

# #2663: the wrong-way dependencies between operation, driver and providers are
# gone. A provider may build on the operation and driver layers; neither of those
# may reach back into a provider. The wire layer, which both sides read, must
# stay provider-free as well.
private DEPENDENCY_ROOT = File.join(__DIR__, "..", "..", "src", "crig")
private LOWER_LAYERS    = %w[operation driver wire]

private def lower_layer_requires(directory : String) : Array(String)
  Dir.glob(File.join(directory, "**", "*.cr")).sort.flat_map do |path|
    relative = path[(DEPENDENCY_ROOT.size + 1)..]
    File.read(path, encoding: "utf-8", invalid: :skip).each_line.with_index(1).compact_map do |line, number|
      stripped = line.strip
      next unless stripped.starts_with?("require ")

      next unless stripped.includes?("providers/")

      "#{relative}:#{number}: #{stripped}"
    end
  end
end

describe "the module dependency direction (upstream #2663)" do
  it "keeps operation, driver and wire free of provider requires" do
    offences = LOWER_LAYERS.flat_map do |layer|
      lower_layer_requires(File.join(DEPENDENCY_ROOT, layer))
    end

    offences.should eq([] of String)
  end

  # The reverse direction is the architecture: a provider names the operations
  # and the driver it drives.
  it "lets a provider require the operation and driver layers" do
    providers = File.join(DEPENDENCY_ROOT, "providers")
    reachable = Dir.glob(File.join(providers, "**", "*.cr")).any? do |path|
      File.read(path, encoding: "utf-8", invalid: :skip).each_line.any? do |line|
        stripped = line.strip
        stripped.starts_with?("require ") &&
          (stripped.includes?("operation/") || stripped.includes?("driver"))
      end
    end

    reachable.should be_true
  end
end
