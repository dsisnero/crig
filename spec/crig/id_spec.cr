require "../spec_helper"

# Ported from `id/tests.rs` (upstream #2419).
describe "Crig ids (v0.43)" do
  it "generates a default-length, URL-safe id" do
    id = Crig.generate_id
    id.size.should eq(Crig::DEFAULT_ID_LEN)
    id.each_char.all? { |char| Crig::ALPHABET.includes?(char) }.should be_true
  end

  it "generates unique ids" do
    Crig.generate_id.should_not eq(Crig.generate_id)
  end

  it "generates a custom length" do
    Crig.generate_id_with_len(8).size.should eq(8)
  end

  it "round-trips and displays a conversation id transparently" do
    id = Crig::ConversationId.from("thread-1")
    id.as_str.should eq("thread-1")
    id.to_s.should eq("thread-1")
    id.to_json.should eq(%("thread-1"))
    Crig::ConversationId.from_json(%("thread-1")).should eq(id)
    Crig::ConversationId.new("thread-1").should eq(id)
  end

  it "mints unique increasing run ids that round-trip" do
    a = Crig::RunId.new
    b = Crig::RunId.new
    a.should_not eq(b)
    (b > a).should be_true
    Crig::RunId.from_raw(a.to_raw).should eq(a)
    Crig::RunId.from_raw(0_u64).should be_nil

    id = Crig::RunId.from_raw(42_u64).not_nil!
    id.to_s.should eq("42")
    Crig::RunId.parse("42").should eq(id)
    expect_raises(Crig::ParseIdError) { Crig::RunId.parse("0") }
    id.inspect.should eq("RunId(42)")
    id.to_json.should eq("42")
    Crig::RunId.from_json("42").should eq(id)
  end
end
