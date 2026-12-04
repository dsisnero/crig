require "../../spec_helper"

# Upstream `json_utils/tests.rs::partial_arguments`: a tool call's argument
# JSON read as far as it goes, for display. Only a call's end states the
# arguments a tool runs with.
private def partial_arguments(text : String) : JSON::Any
  Crig::JSONUtils.parse_partial_arguments(text)
end

describe "Crig::JSONUtils.parse_partial_arguments" do
  it "keeps what cut-off text states" do
    {
      {"", "{}"},
      {"   ", "{}"},
      {"{", "{}"},
      {"{\"path", "{}"},
      {"{\"path\":", "{}"},
      {"{\"path\": \"no", %q({"path":"no"})},
      {"{\"path\": \"notes.md\",", %q({"path":"notes.md"})},
      {"{\"path\": \"notes.md\", \"con", %q({"path":"notes.md"})},
      {"{\"a\": {\"b\": [1, 2", %q({"a":{"b":[1,2]}})},
      {"{\"a\": [{\"b\": \"c\"}, {\"d", %q({"a":[{"b":"c"},{}]})},
      {"{\"a\": 1, \"b\": 2,", %q({"a":1,"b":2})},
      {"{\"line\": \"one\\ntw", %q({"line":"one\ntw"})},
      {"{\"quote\": \"say \\\"hi", %q({"quote":"say \"hi"})},
    }.each do |text, expected|
      partial_arguments(text).should eq(JSON.parse(expected)), text
    end
  end

  it "keeps the string before an escape cut short" do
    {
      {"{\"a\": \"x\\", %q({"a":"x"})},
      {"{\"a\": \"x\\u", %q({"a":"x"})},
      {"{\"a\": \"x\\u00", %q({"a":"x"})},
      {"{\"a\": \"x\\u00e", %q({"a":"x"})},
      {"{\"a\": \"x\\u00e9", %q({"a":"xé"})},
      {"{\"a\": \"x\\\\u00", %q({"a":"x\\u00"})},
    }.each do |text, expected|
      partial_arguments(text).should eq(JSON.parse(expected)), text
    end
  end

  it "drops numbers and literals cut short until they are valid" do
    {
      {"{\"n\": 1", %q({"n":1})},
      {"{\"n\": 1.", "{}"},
      {"{\"n\": -", "{}"},
      {"{\"n\": 1e", "{}"},
      {"{\"n\": 1.5", %q({"n":1.5})},
      {"{\"b\": tru", "{}"},
      {"{\"b\": true", %q({"b":true})},
      {"{\"v\": nul", "{}"},
      {"{\"a\": 1, \"v\": nul", %q({"a":1})},
    }.each do |text, expected|
      partial_arguments(text).should eq(JSON.parse(expected)), text
    end
  end

  it "repairs raw control characters and stray backslashes" do
    partial_arguments(%({"text": "line one\nline two\ttabbed"}))
      .should eq(JSON.parse(%({"text": "line one\\nline two\\ttabbed"})))
    partial_arguments(%({"path": "C:\\Users\\me"}))
      .should eq(JSON.parse(%({"path": "C:\\\\Users\\\\me"})))
    partial_arguments(%({"text": "cut\nshort))
      .should eq(JSON.parse(%({"text": "cut\\nshort"})))
  end

  it "parses a complete object as the JSON parser does" do
    text = %({"path": "a.md", "content": "x\\ny \\"q\\" \\u00e9", "n": [1, 2.5, -3e2], "o": {"t": true, "f": null}})
    partial_arguments(text).should eq(JSON.parse(text))
  end

  it "reads a top level that is not an object as empty" do
    ["[1, 2]", "[1, 2", %q("str"), %q("str), "12", "true", "null", "not json"].each do |text|
      partial_arguments(text).should eq(JSON.parse("{}")), text
    end
  end

  it "parses every prefix and the whole text exactly" do
    wholes = [
      %({"path": "notes/today.md", "content": "Line one.\\nLine \\"two\\" \\\\ é ✓\\n\\tIndented."}),
      %({"x": 1, "y": -2.5, "z": 3e10, "flags": [true, false, null], "nested": {"a": [{"b": "c"}]}}),
      %({"query": "", "limit": 0, "filters": {}, "tags": []}),
    ]
    wholes.each do |text|
      text.size.times do |cut|
        partial_arguments(text[0, cut]).as_h?.should_not be_nil, text[0, cut]
      end
      partial_arguments(text).should eq(JSON.parse(text))
    end
  end

  it "is the door the stream vocabulary points at" do
    Crig::Streaming.parse_partial_arguments(%({"a": 1, "b)).should eq(JSON.parse(%({"a":1})))
  end
end
