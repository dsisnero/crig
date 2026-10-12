require "../spec_helper"

describe Crig::AudioGenerationRequestBuilder do
  it "defaults speed to 1.0 and additional params to none" do
    request = Crig::AudioGenerationRequestBuilder.new(FakeAudioGenerationModel.new, "hi", "alloy").build

    request.text.should eq("hi")
    request.voice.should eq("alloy")
    request.speed.should eq(1.0_f32)
    request.additional_params.should be_nil
  end

  it "sets the speed" do
    request = Crig::AudioGenerationRequestBuilder.new(FakeAudioGenerationModel.new, "hi", "alloy")
      .speed(1.5_f32)
      .build

    request.speed.should eq(1.5_f32)
  end

  it "merges repeated additional params and clears on none" do
    request = Crig::AudioGenerationRequestBuilder.new(FakeAudioGenerationModel.new, "hi", "alloy")
      .additional_params(JSON.parse(%({"a":1,"nested":{"x":1}})))
      .additional_params(JSON.parse(%({"b":2,"nested":{"y":2}})))
      .build

    request.additional_params.should eq(JSON.parse(%({"a":1,"b":2,"nested":{"y":2}})))

    cleared = Crig::AudioGenerationRequestBuilder.new(FakeAudioGenerationModel.new, "hi", "alloy")
      .additional_params(JSON.parse(%({"a":1})))
      .additional_params_opt(nil)
      .build

    cleared.additional_params.should be_nil
  end
end
