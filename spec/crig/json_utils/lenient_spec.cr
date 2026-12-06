require "../../spec_helper"

# Upstream `json_utils.rs::Lenient`: each accessor answers nil, or an empty
# array, for a field that is missing or of another type, and never fails.
private alias Lenient = Crig::JSONUtils::Lenient

private def lenient_reply : JSON::Any
  JSON.parse(%({"id":"r1","usage":{"input_tokens":"7"},"output":null}))
end

describe "Crig::JSONUtils::Lenient" do
  it "reads the pinned reply: a string, a stringified counter and an absent array" do
    reply = lenient_reply

    Lenient.str(reply, "id").should eq("r1")
    Lenient.as_u64_lenient(Lenient.at(reply, "/usage/input_tokens")).should eq(7_u64)
    Lenient.arr(reply, "output").should be_empty
  end

  it "reads a string, and nothing from another type" do
    reply = lenient_reply

    Lenient.str(reply, "id").should eq("r1")
    Lenient.str(reply, "usage").should be_nil
    Lenient.str(reply, "absent").should be_nil
    Lenient.str(JSON.parse("[]"), "id").should be_nil
    Lenient.str(nil, "id").should be_nil
  end

  it "reads an unsigned integer from a number or a numeric string" do
    reply = JSON.parse(%({"number":12,"string":" 7 ","negative":-1,"fraction":1.5,"word":"none","flag":true}))

    Lenient.u64(reply, "number").should eq(12_u64)
    Lenient.u64(reply, "string").should eq(7_u64)
    Lenient.u64(reply, "negative").should be_nil
    Lenient.u64(reply, "fraction").should be_nil
    Lenient.u64(reply, "word").should be_nil
    Lenient.u64(reply, "flag").should be_nil
    Lenient.u64(reply, "absent").should be_nil
  end

  it "saturates an integral float past the unsigned range, as the pinned cast does" do
    Lenient.as_u64_lenient(JSON.parse((UInt64::MAX.to_f64 * 2).to_s)).should eq(UInt64::MAX)
    Lenient.as_u64_lenient(JSON.parse("2.0")).should eq(2_u64)
  end

  it "reads a signed integer and a float from a number or a numeric string" do
    reply = JSON.parse(%({"signed":-2,"text":" -3 ","float":1.5,"float_text":" 2.25 ","word":"none"}))

    Lenient.i64(reply, "signed").should eq(-2_i64)
    Lenient.i64(reply, "text").should eq(-3_i64)
    Lenient.i64(reply, "float").should be_nil
    Lenient.i64(reply, "word").should be_nil
    Lenient.f64(reply, "float").should eq(1.5)
    Lenient.f64(reply, "float_text").should eq(2.25)
    Lenient.f64(reply, "signed").should eq(-2.0)
    Lenient.f64(reply, "word").should be_nil
  end

  it "reads a boolean, an object and an array only in their own shape" do
    reply = JSON.parse(%({"flag":true,"object":{"a":1},"list":[1,2],"text":"value"}))

    Lenient.bool(reply, "flag").should be_true
    Lenient.bool(reply, "text").should be_nil
    Lenient.obj(reply, "object").should eq({"a" => JSON.parse("1")})
    Lenient.obj(reply, "list").should be_nil
    Lenient.arr(reply, "list").size.should eq(2)
    Lenient.arr(reply, "object").should be_empty
    Lenient.arr(reply, "absent").should be_empty
  end

  it "walks a JSON pointer through objects and arrays, escaping `~1` and `~0`" do
    reply = JSON.parse(
      %({"a":{"b":[{"c":"deep"},"second"]},"a/b":1,"a~b":2,"zero":"first"})
    )

    Lenient.at(reply, "/a/b/0/c").should eq(JSON.parse(%("deep")))
    Lenient.at(reply, "/a/b/1").should eq(JSON.parse(%("second")))
    Lenient.at(reply, "/a~1b").should eq(JSON.parse("1"))
    Lenient.at(reply, "/a~0b").should eq(JSON.parse("2"))
    Lenient.at(reply, "").should eq(reply)
    Lenient.at(reply, "/a/absent").should be_nil
    Lenient.at(reply, "/a/b/2").should be_nil
    Lenient.at(reply, "/a/b/01").should be_nil
    Lenient.at(reply, "a/b/0").should be_nil
    Lenient.at(nil, "/a").should be_nil
  end

  it "reads a null pointer target as no value" do
    Lenient.at(lenient_reply, "/output").should be_nil
    Lenient.at(JSON.parse("null"), "").should be_nil
  end
end
