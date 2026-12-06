require "../../spec_helper"

# Upstream `json_utils/tests.rs::text_that_states_no_object_has_none`: the
# partial-object read answers nil, not an empty object, when no prefix of the
# text states an object.
describe "Crig::JSONUtils.parse_partial_object" do
  it "answers none for text that states no object" do
    ["not json", "[1, 2", %q("str"), "12"].each do |text|
      Crig::JSONUtils.parse_partial_object(text).should be_nil, text
    end
  end

  it "answers the object a cut-off prefix states" do
    Crig::JSONUtils.parse_partial_object(%({"path": "notes.md", "content": "Hel")).should eq(
      JSON.parse(%({"path":"notes.md","content":"Hel"})),
    )
  end
end
