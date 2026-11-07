require "../spec_helper"

# The `rig-typesafeai` recorded fixtures (upstream
# `crates/rig-typesafeai/fixtures/`, #2550), copied rather than read from the
# pinned checkout so the specs run without the submodule.
module Crig::TypesafeaiFixtures
  def self.read(name : String) : String
    File.read(File.join(__DIR__, "..", "fixtures", "typesafeai", name))
  end

  def self.parse(name : String) : JSON::Any
    JSON.parse(read(name))
  end
end
