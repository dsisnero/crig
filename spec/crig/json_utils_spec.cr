require "../spec_helper"

describe Crig::JSONUtils do
  it "serializes and deserializes stringified json" do
    dummy = DummyStringifiedJSON.new(JSON.parse(%({"key":"value"})))
    serialized = dummy.to_json
    inner = %({"key":"value"})
    payload = %({"data":#{inner.to_json}})
    parsed = DummyStringifiedJSON.from_json(payload)

    serialized.should eq(payload)
    parsed.data["key"].as_s.should eq("value")
  end

  it "deserializes empty stringified json as an empty object" do
    parsed = DummyStringifiedJSON.from_json(%({"data":""}))

    parsed.data.as_h.should eq({} of String => JSON::Any)
  end

  it "parses empty or valid tool arguments strings" do
    Crig::JSONUtils.parse_tool_arguments("").as_h.should eq({} of String => JSON::Any)
    Crig::JSONUtils.parse_tool_arguments("   ").as_h.should eq({} of String => JSON::Any)
    Crig::JSONUtils.parse_tool_arguments(%({"city":"Denver"}))["city"].as_s.should eq("Denver")
  end

  it "deserializes maybe-stringified json from strings and objects" do
    stringified_payload = Crig::Providers::OpenAI.build_json_any do |json|
      json.object do
        json.field "data", %({"city":"Denver"})
      end
    end

    DummyMaybeStringifiedJSON.from_json(stringified_payload.to_json).data["city"].as_s.should eq("Denver")
    DummyMaybeStringifiedJSON.from_json(%({"data":{"city":"Denver"}})).data["city"].as_s.should eq("Denver")
    DummyMaybeStringifiedJSON.from_json(%({"data":""})).data.as_h.should eq({} of String => JSON::Any)
  end
  # upstream `test_merge` / `test_merge_inplace`: merging combines two JSON
  # objects key by key, the second winning where both name a key, and the
  # in-place form leaves the receiver holding the union.
  describe ".merge and .merge_inplace" do
    it "merges two objects into one, the second winning a shared key" do
      left = JSON.parse(%({"key1":"value1","shared":"old"}))
      right = JSON.parse(%({"key2":"value2","shared":"new"}))

      Crig::JSONUtils.merge(left, right).should eq(
        JSON.parse(%({"key1":"value1","key2":"value2","shared":"new"})),
      )
      # The receiver is untouched: `merge` returns a new value.
      left.should eq(JSON.parse(%({"key1":"value1","shared":"old"})))
    end

    it "merges in place, leaving the receiver holding both keys" do
      left = JSON.parse(%({"key1":"value1"}))
      Crig::JSONUtils.merge_inplace(left, JSON.parse(%({"key2":"value2"})))

      left.should eq(JSON.parse(%({"key1":"value1","key2":"value2"})))
    end
  end
  # upstream `json_utils/tests.rs`: identical content must encode to identical
  # bytes however the map was built. Without sorting, every request carrying such
  # a map gets a different wire prefix — a permanent prompt-cache miss, and a
  # recorded request that will not replay.
  describe ".to_canonical_string" do
    it "is independent of the order the entries were inserted in" do
      forward = JSON.parse(%({"map":{"alpha":1,"beta":2,"gamma":3,"delta":4}}))
      reverse = JSON.parse(%({"map":{"delta":4,"gamma":3,"beta":2,"alpha":1}}))

      Crig::JSONUtils.to_canonical_string(forward).should eq(
        Crig::JSONUtils.to_canonical_string(reverse)
      )
      Crig::JSONUtils.to_canonical_string(forward).should eq(
        %({"map":{"alpha":1,"beta":2,"delta":4,"gamma":3}})
      )
    end

    it "sorts keys at every depth and leaves array order alone" do
      value = JSON.parse(%({"outer":{"b":[{"z":1,"a":2}],"a":{"d":1,"c":2}},"list":[3,1,2]}))

      Crig::JSONUtils.to_canonical_string(value).should eq(
        %({"list":[3,1,2],"outer":{"a":{"c":2,"d":1},"b":[{"a":2,"z":1}]}})
      )
    end

    it "keeps scalars, nulls and compactness as they are" do
      Crig::JSONUtils.to_canonical_string(JSON.parse(%(  { "a" : [ 1 , true , null ] }  ))).should eq(
        %({"a":[1,true,null]})
      )
      Crig::JSONUtils.to_canonical_string(JSON.parse(%("text"))).should eq(%("text"))
    end
  end
end

# The full-width reading boundary: upstream's JSON values hold `u64`, while
# Crystal's `JSON::Any` holds `Int64`. An integer past the signed range is kept
# as the exact digits its wire stated, and the readers that accept numeric
# strings — `#lenient_u64`, a provider's offset reader — read it back exactly.
describe "Crig::JSONUtils.parse_full_width" do
  it "keeps an integer past the signed range as its exact decimal string" do
    value = Crig::JSONUtils.parse_full_width(
      %({"small":12,"huge":#{UInt64::MAX},"negative":-9223372036854775809,"float":1.5})
    ).as_h

    value["small"].as_i64.should eq(12)
    value["huge"].as_s.should eq(UInt64::MAX.to_s)
    value["negative"].as_s.should eq("-9223372036854775809")
    value["float"].as_f.should eq(1.5)
  end

  it "reads every other token as JSON does" do
    text = %({"object":{"a":[null,true,false,"text",2]},"top":"value"})
    Crig::JSONUtils.parse_full_width(text).should eq(JSON.parse(text))
  end

  it "reads a full-width digit string back as an unsigned integer" do
    huge = Crig::JSONUtils.parse_full_width(%({"count":#{UInt64::MAX}})).as_h["count"]
    Crig::JSONUtils::Lenient.as_u64_lenient(huge).should eq(UInt64::MAX)
    # A value a provider literally spelled as a string is read the same way,
    # as the pinned lenient reader does.
    Crig::JSONUtils::Lenient.as_u64_lenient(JSON.parse(%(" #{UInt64::MAX - 1} "))).should eq(UInt64::MAX - 1)
    # Negative, fractional and non-numeric values are not counts.
    Crig::JSONUtils::Lenient.as_u64_lenient(JSON.parse("-1")).should be_nil
    Crig::JSONUtils::Lenient.as_u64_lenient(JSON.parse("1.5")).should be_nil
    Crig::JSONUtils::Lenient.as_u64_lenient(JSON.parse(%("none"))).should be_nil
    # An integral float past the range saturates, as the pinned cast does.
    Crig::JSONUtils::Lenient.as_u64_lenient(JSON.parse((UInt64::MAX.to_f64 * 2).to_s)).should eq(UInt64::MAX)
  end
end
