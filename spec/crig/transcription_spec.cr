require "../spec_helper"

describe Crig::TranscriptionRequestBuilder do
  it "does not validate data for nonemptiness (upstream #2583)" do
    request = Crig::TranscriptionRequestBuilder.new(FakeTranscriptionModel.new).build

    request.data.should be_empty
    request.filename.should eq("file")
    request.additional_params.should be_nil
  end

  it "restores the default filename when cleared" do
    request = Crig::TranscriptionRequestBuilder.new(FakeTranscriptionModel.new)
      .data(Bytes[1_u8, 2_u8, 3_u8])
      .filename("a.mp3")
      .filename(nil)
      .build

    request.filename.should eq("file")
  end

  it "clears additional params on none" do
    request = Crig::TranscriptionRequestBuilder.new(FakeTranscriptionModel.new)
      .data(Bytes[1_u8])
      .additional_params(JSON.parse(%({"a":1})))
      .additional_params_opt(nil)
      .build

    request.additional_params.should be_nil
  end

  it "raises reading a missing file" do
    expect_raises(File::NotFoundError) do
      Crig::TranscriptionRequestBuilder.new(FakeTranscriptionModel.new).load_file("/nonexistent/rig/clip.wav")
    end
  end
end
