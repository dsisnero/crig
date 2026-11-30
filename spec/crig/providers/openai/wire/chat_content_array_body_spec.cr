require "../../../../spec_helper"

private alias ArrayBody = Crig::Providers::OpenAI::Wire::Chat::ContentArrayBody

describe "Pinned Chat content array finalization" do
  it "flattens every Mira array by text field alone and preserves unrelated fields" do
    body = JSON.parse(%({"messages":[
      {"role":"assistant","content":[{"type":"image_url","text":"first"},{"type":"refusal","refusal":"ignored"},1,{"text":12},{"type":"future","text":"second"}],"name":"kept","reasoning_content":"kept","tool_calls":[{"id":"raw"}]},
      {"role":"tool","content":[],"tool_call_id":"raw"},
      {"role":"assistant","content":"","vendor":"kept"},
      {"role":"system","content":{"type":"text","text":"object"}}
    ],"temperature":0.25}))
    ArrayBody.apply(body, all_parts: true).should eq(JSON.parse(%({"messages":[
      {"role":"assistant","content":"first\\nsecond","name":"kept","reasoning_content":"kept","tool_calls":[{"id":"raw"}]},
      {"role":"tool","content":"","tool_call_id":"raw"},
      {"role":"assistant","content":"","vendor":"kept"},
      {"role":"system","content":{"type":"text","text":"object"}}
    ],"temperature":0.25})))
  end

  it "keeps Perplexity selective while sharing the same finalizer" do
    body = JSON.parse(%({"messages":[
      {"role":"user","content":[{"type":"text","text":"a"},{"type":"text","text":"b"}]},
      {"role":"assistant","content":[{"type":"text","text":"a"},{"type":"future","text":"b"}]},
      {"role":"assistant","content":[]}
    ]}))
    ArrayBody.apply(body).should eq(JSON.parse(%({"messages":[
      {"role":"user","content":"a\\nb"},
      {"role":"assistant","content":[{"type":"text","text":"a"},{"type":"future","text":"b"}]},
      {"role":"assistant","content":""}
    ]})))
  end

  it "leaves non-array bodies and message shapes unchanged" do
    [%({"messages":null}), %({"messages":[null,3,{"role":"user","content":null}]}), %([])].each do |json|
      body = JSON.parse(json)
      ArrayBody.apply(body, all_parts: true).should eq(JSON.parse(json))
    end
  end
end
