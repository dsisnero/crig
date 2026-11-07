require "../../../spec_helper"

# Runtime question definitions (upstream `rig-typesafeai/src/dynamic.rs`,
# #2550): a `DynamicQuery` validates every definition before sending and
# validates every answer before returning it.
private alias JevDynamicQuery = Crig::Providers::Typesafeai::DynamicQuery
private alias JevQuestion = Crig::Providers::Typesafeai::Question
private alias JevValidation = Crig::Providers::Typesafeai::Validation

private def jev_dynamic_question(json : String) : JevQuestion
  JevQuestion.from_json_value(JSON.parse(json))
end

private def jev_dynamic_query(definitions : Hash(String, JevQuestion)) : JevDynamicQuery
  JevDynamicQuery.new(definitions)
end

describe Crig::Providers::Typesafeai::DynamicQuery do
  # upstream `dynamic_query_rejects_invalid_runtime_definitions`
  it "refuses invalid runtime definitions" do
    expect_raises(Crig::ProviderError) do
      JevDynamicQuery.new({} of String => JevQuestion)
    end

    [
      {"", %({"type":"noul","instructions":"Ready?"})},
      {"score", %({"type":"score","instructions":"Rate","criteria":[]})},
      {"score", %({"type":"score","instructions":"Rate","criteria":["one"]})},
      {"choice", %({"type":"choice","instructions":"Choose","criteria":{"":"bad","a":"good"}})},
      {"choice", %({"type":"choice","instructions":"Choose","criteria":{"a":true,"b":"good"}})},
      {"gate", %({"type":"noul","instructions":3})},
      {"gate", %({"type":"noul","instructions":"Ready?","criteria":{"yes":"yes","no":"no"}})},
    ].each do |(id, definition)|
      expect_raises(Crig::ProviderError) do
        JevDynamicQuery.new({id => jev_dynamic_question(definition)})
      end
    end
  end

  it "serializes and decodes a runtime definition set" do
    query = JevDynamicQuery.new({
      "gate" => jev_dynamic_question(
        %({"type":"noul","instructions":"Ready?","criteria":{"true":"yes","false":"no"}})
      ),
    })

    JevValidation.request_ids(query.questions_json).should eq(Set{"gate"})

    answers = query.decode(JSON.parse(%({"gate":{"type":"noul","noul":0.8}})))
    answers["gate"].kind.noul?.should be_true
    answers["gate"].noul.should eq(0.8)
  end

  it "refuses a reply that does not answer every definition" do
    query = JevDynamicQuery.new({
      "gate" => jev_dynamic_question(%({"type":"noul","instructions":"Ready?"})),
    })

    expect_raises(Crig::ProviderError) do
      query.decode(JSON.parse(%({})))
    end

    expect_raises(Crig::ProviderError) do
      query.decode(JSON.parse(%({"gate":{"type":"choice","choice":"yes","confidence":1.0,"probabilities":{"yes":1.0}}})))
    end
  end
end
