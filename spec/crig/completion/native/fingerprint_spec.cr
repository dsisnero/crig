require "../../../spec_helper"

private struct UnserializableFingerprintValue
  def to_json(json : JSON::Builder) : Nil
    raise JSON::Error.new("cannot serialize this projection")
  end
end

describe Crig::Completion::Fingerprint do
  it "keeps the offset fingerprint when a canonical projection cannot serialize" do
    Crig::Completion::Fingerprint.of(UnserializableFingerprintValue.new).to_json.should eq(%("cbf29ce484222325"))
  end

  it "keeps argument key order and float digits stable over a stored JSON round trip" do
    arguments = JSON.parse(%({"zeta":1,"alpha":{"y":0.1,"x":[2.7182818284591,1e-7]}}))
    fingerprint = Crig::Completion::Fingerprint.of(arguments)
    Crig::Completion::Fingerprint.of(JSON.parse(arguments.to_json)).should eq(fingerprint)
    reordered = JSON.parse(%({"alpha":{"x":[2.7182818284591,1e-7],"y":0.1},"zeta":1}))
    Crig::Completion::Fingerprint.of(reordered).should eq(fingerprint)
    Crig::Completion::Fingerprint.from_json(fingerprint.to_json).should eq(fingerprint)
    fingerprint.to_json.should match(/\A"[0-9a-f]{16}"\z/)
  end

  it "normalizes whole numbers but preserves fractional and array-order changes" do
    original = JSON.parse(%({"limit":20.0,"scale":0.5}))
    stored = JSON.parse(%({"scale":0.5,"limit":20}))
    Crig::Completion::Fingerprint.of(stored).should eq(Crig::Completion::Fingerprint.of(original))
    Crig::Completion::Fingerprint.of({"scale" => 0.5}).should_not eq(Crig::Completion::Fingerprint.of({"scale" => 1}))
    Crig::Completion::Fingerprint.of([1, 2]).should_not eq(Crig::Completion::Fingerprint.of([2, 1]))
  end

  # Fixed vectors from native.rs's sorted/FNV code run with serde_json 1.0.150.
  # These catch a different float printer or process-dependent Crystal hash.
  it "matches the pinned Rust hash bytes, including exponent thresholds and negative zero" do
    Crig::Completion::Fingerprint.of(JSON.parse(%({"zeta":1,"alpha":{"y":0.1,"x":[2.7182818284591,1e-7]}}))).to_json.should eq(%("110696a4c1d60c98"))
    Crig::Completion::Fingerprint.of({"limit" => 20.0, "scale" => 0.5}).to_json.should eq(%("0c17f3dfd170fd3b"))
    floats = [1e-5, 1e-6, 1e-7, 1.2345678901234567, -0.0, 1e20, 1e21, Float64::MAX, 5e-324]
    Crig::Completion::Fingerprint.of(floats).to_json.should eq(%("e45769a2dd04678b"))
    Crig::Completion::Fingerprint.of({UInt64::MAX, Int64::MIN, 18446744073709551616.0}).to_json.should eq(%("c6422ccb793d7966"))
    unicode = JSON.parse(%({"雪":"é\\n\\t\\u0000", "a": [true,null,false]}))
    Crig::Completion::Fingerprint.of(unicode).to_json.should eq(%("dc54aae3a22a8d33"))
  end

  it "accepts the pin's hexadecimal input and writes sixteen lowercase digits" do
    Crig::Completion::Fingerprint.from_json(%("f")).to_json.should eq(%("000000000000000f"))
    Crig::Completion::Fingerprint.from_json(%("FFFFFFFFFFFFFFFF")).to_json.should eq(%("ffffffffffffffff"))
    [%("not hex"), %("10000000000000000"), %(""), %(" f"), %("f "), %("0xff"), %("f_f"), "1234", "null"].each do |input|
      expect_raises(JSON::ParseException) { Crig::Completion::Fingerprint.from_json(input) }
    end
  end
end
