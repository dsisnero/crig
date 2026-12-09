require "../spec_helper"

# The six request fields upstream's `builder_tests.rs` compares, in its shape.
private def transcription_fields(request : Crig::TranscriptionRequest) : JSON::Any
  JSON.parse(JSON.build do |json|
    json.object do
      json.field "data" do
        json.array { request.data.each { |byte| json.number(byte) } }
      end
      json.field "filename", request.filename
      json.field "language", request.language
      json.field "prompt", request.prompt
      json.field "temperature", request.temperature
      json.field "additional_params", request.additional_params
    end
  end)
end

describe Crig::TranscriptionRequestBuilder do
  # Ported from upstream `transcription/builder_tests.rs`'s
  # `builds_the_requests_the_typestate_builder_built`: the requests match what
  # the replaced typestate builder produced for the same inputs, captured
  # before it was removed.
  it "builds the requests the typestate builder built" do
    dir = File.join(Dir.tempdir, "crig-transcription-#{Process.pid}")
    Dir.mkdir_p(dir)
    path = File.join(dir, "clip.wav")
    File.write(path, Bytes[9_u8, 8_u8, 7_u8])

    begin
      cases = [
        {
          Crig::TranscriptionRequestBuilder.new(Bytes.empty)
            .data(Bytes[1_u8, 2_u8, 3_u8])
            .build,
          %({"data":[1,2,3],"filename":"file","language":null,"prompt":null,) +
          %("temperature":null,"additional_params":null}),
        },
        {
          Crig::TranscriptionRequestBuilder.new(Bytes.empty)
            .data(Bytes[1_u8])
            .filename("a.mp3")
            .language("en")
            .prompt("ctx")
            .temperature(0.5)
            .build,
          %({"data":[1],"filename":"a.mp3","language":"en","prompt":"ctx",) +
          %("temperature":0.5,"additional_params":null}),
        },
        {
          # Repeated calls merge key by key, later keys winning the whole value
          # — a nested object is replaced, not merged deeper.
          Crig::TranscriptionRequestBuilder.new(Bytes.empty)
            .data(Bytes[1_u8])
            .additional_params(JSON.parse(%({"a":1,"nested":{"x":1}})))
            .additional_params(JSON.parse(%({"b":2,"nested":{"y":2}})))
            .build,
          %({"data":[1],"filename":"file","language":null,"prompt":null,) +
          %("temperature":null,"additional_params":{"a":1,"b":2,"nested":{"y":2}}}),
        },
        {
          Crig::TranscriptionRequestBuilder.from_file(path)
            .build,
          %({"data":[9,8,7],"filename":"clip.wav","language":null,"prompt":null,) +
          %("temperature":null,"additional_params":null}),
        },
        {
          # Clearing the name restores the default without dropping the audio.
          Crig::TranscriptionRequestBuilder.from_file(path)
            .filename(nil)
            .build,
          %({"data":[9,8,7],"filename":"file","language":null,"prompt":null,) +
          %("temperature":null,"additional_params":null}),
        },
      ]

      cases.each do |(request, expected)|
        transcription_fields(request).should eq(JSON.parse(expected))
      end
    ensure
      File.delete?(path)
      Dir.delete?(dir)
    end
  end

  it "does not validate data for nonemptiness (upstream #2583)" do
    request = Crig::TranscriptionRequestBuilder.new(Bytes.empty).build

    request.data.should be_empty
    request.filename.should eq("file")
    request.additional_params.should be_nil
  end

  it "restores the default filename when cleared" do
    request = Crig::TranscriptionRequestBuilder.new(Bytes.empty)
      .data(Bytes[1_u8, 2_u8, 3_u8])
      .filename("a.mp3")
      .filename(nil)
      .build

    request.filename.should eq("file")
  end

  it "clears additional params on none" do
    request = Crig::TranscriptionRequestBuilder.new(Bytes.empty)
      .data(Bytes[1_u8])
      .additional_params(JSON.parse(%({"a":1})))
      .additional_params_opt(nil)
      .build

    request.additional_params.should be_nil
  end

  # Upstream `transcription/builder_tests.rs::a_missing_file_reports_the_read_error`:
  # the read error reaches the caller unchanged — its kind is the file's.
  it "reports the read error for a missing file" do
    error = expect_raises(File::NotFoundError) do
      Crig::TranscriptionRequestBuilder.from_file("/nonexistent/rig/clip.wav")
    end

    error.message.to_s.should contain("clip.wav")
  end

  # The pinned associated constructor: the builder's data is the file's bytes
  # and its name is the path's base name, which `#filename(nil)` still resets.
  it "builds from a file's bytes and base name" do
    dir = File.join(Dir.tempdir, "crig-transcription-from-file-#{Process.pid}")
    Dir.mkdir_p(dir)
    path = File.join(dir, "clip.wav")
    File.write(path, Bytes[9_u8, 8_u8])

    begin
      request = Crig::TranscriptionRequestBuilder.from_file(path).build
      request.data.should eq(Bytes[9_u8, 8_u8])
      request.filename.should eq("clip.wav")
    ensure
      File.delete?(path)
      Dir.delete?(dir)
    end
  end
end
