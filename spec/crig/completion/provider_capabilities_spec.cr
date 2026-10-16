require "../../spec_helper"

# Ported from `completion/request/tests.rs`
# (`provider_capabilities_are_externally_configurable_from_default`) plus the
# default/declaration contract of `completion::ProviderCapabilities`
# (upstream #2632).
describe Crig::Completion::ProviderCapabilities do
  it "is externally configurable from the conservative default" do
    capabilities = Crig::Completion::ProviderCapabilities.new
      .with_native_output_tool_composition(true)

    capabilities.composes_native_output_with_tools?.should be_true
    Crig::Completion::ProviderCapabilities.new.composes_native_output_with_tools?.should be_false
    Crig::Completion::ProviderCapabilities.new.should eq(Crig::Completion::ProviderCapabilities.new)
  end

  it "defaults every declared capability to false" do
    capabilities = Crig::Completion::ProviderCapabilities.new
    capabilities.composes_native_output_with_tools?.should be_false
    capabilities.rejects_forced_tool_choice?.should be_false
  end

  it "declares a rejected forced tool choice" do
    Crig::Completion::ProviderCapabilities.new
      .with_forced_tool_choice_rejected(true)
      .rejects_forced_tool_choice?
      .should be_true
  end
end
