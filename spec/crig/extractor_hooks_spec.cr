require "../spec_helper"

module Crig
  struct ExtractPerson
    include JSON::Serializable
    getter name : String
    getter age : Int32
  end

  describe Extractor do
    it "routes through runner when extractor uses agent runner" do
      model = FixedJSONCompletionModel.new(%({"name":"John Doe","age":30}))
      extractor = ExtractorBuilder(FixedJSONCompletionModel, ExtractPerson)
        .new(model)
        .build

      result = extractor.extract("John Doe is 30 years old")
      result.should be_a(ExtractPerson)
      result.name.should eq("John Doe")
      result.age.should eq(30)

      request = model.last_request.not_nil!
      request.tools.map(&.name).should contain(SUBMIT_TOOL_NAME)
      request.tool_choice.not_nil!.kind.required?.should be_true
    end
  end
end
