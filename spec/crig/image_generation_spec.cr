require "../spec_helper"

describe Crig::ImageGenerationRequestBuilder do
  it "defaults width and height to 256 and additional params to none" do
    request = Crig::ImageGenerationRequestBuilder.new(FakeImageGenerationModel.new, "lake").build

    request.prompt.should eq("lake")
    request.width.should eq(256)
    request.height.should eq(256)
    request.additional_params.should be_nil
  end

  it "sets width and height" do
    request = Crig::ImageGenerationRequestBuilder.new(FakeImageGenerationModel.new, "lake")
      .width(1024)
      .height(512)
      .build

    request.width.should eq(1024)
    request.height.should eq(512)
  end

  it "merges repeated additional params and clears on none" do
    request = Crig::ImageGenerationRequestBuilder.new(FakeImageGenerationModel.new, "lake")
      .additional_params(JSON.parse(%({"a":1,"nested":{"x":1}})))
      .additional_params(JSON.parse(%({"b":2,"nested":{"y":2}})))
      .build

    request.additional_params.should eq(JSON.parse(%({"a":1,"b":2,"nested":{"y":2}})))

    cleared = Crig::ImageGenerationRequestBuilder.new(FakeImageGenerationModel.new, "lake")
      .additional_params(JSON.parse(%({"a":1})))
      .additional_params_opt(nil)
      .build

    cleared.additional_params.should be_nil
  end
end
