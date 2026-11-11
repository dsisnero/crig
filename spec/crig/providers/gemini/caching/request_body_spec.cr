require "../../../../spec_helper"

# Gemini's automatic-cache request math (upstream
# `providers/gemini/caching.rs`, the "request bodies: parsing, digests,
# stripping and cache bodies" section). Everything here is decided from a
# `generateContent` body's bytes alone: no transport, no clock, no book.
private def cache_request_math
  Crig::Providers::Gemini::Caching::RequestBody
end

private def cache_body_json(
  body : String,
  covers : Int32 = 0,
  display_name : String = "rig-run",
  ttl_secs : UInt64 = 3600_u64,
  model : String = "gemini-3.8-flash",
) : JSON::Any
  parsed = cache_request_math.parse(body.to_slice)
  raise "the body parses" unless parsed
  raw = cache_request_math.cache_body(model, parsed, covers, display_name, ttl_secs)
  raise "the cache body builds" unless raw
  JSON.parse(String.new(raw))
end

# A body shaped like the port's own: a prefix, two contents, and the
# generation config as the one "rest" field.
private def cache_sample_body(
  system : String = %({"parts":[{"text":"be brief"}]}),
  first : String = %({"role":"user","parts":[{"text":"hello"}]}),
  second : String = %({"role":"model","parts":[{"text":"hi"}]}),
) : String
  %({"contents":[#{first},#{second}],"generationConfig":{"temperature":0.2},"systemInstruction":#{system}})
end

describe "Gemini automatic-cache request math" do
  it "parses a request into its prefix, its contents and the rest" do
    body = %({"systemInstruction":{"parts":[{"text":"be brief"}]},"tools":[{"functionDeclarations":[]}],"contents":[{"role":"user","parts":[{"text":"hi"}]}],"generationConfig":{"temperature":0.2}})
    parsed = cache_request_math.parse(body.to_slice).not_nil!

    # The three prefix fields are what a cache holds; the rest are replayed
    # verbatim beside `cachedContent`.
    parsed.prefix_size.should eq(3)
    parsed.prefix[0].should eq(%({"parts":[{"text":"be brief"}]}))
    parsed.prefix[1].should eq(%([{"functionDeclarations":[]}]))
    parsed.prefix[2].should be_nil
    parsed.contents.should eq([%({"role":"user","parts":[{"text":"hi"}]})])
    parsed.rest.should eq([{"generationConfig", %({"temperature":0.2})}])
    parsed.has_cached_content?.should be_false
  end

  it "keeps each value's exact bytes, insignificant whitespace included" do
    # The digest and the cache body are built from these bytes, so the parser
    # must not normalize them (upstream keeps each field as a `RawValue`).
    body = %({"contents":[ { "role" : "user" , "parts":[{"text":"hi"}] } ]})
    parsed = cache_request_math.parse(body.to_slice).not_nil!
    parsed.contents.first.should eq(%({ "role" : "user" , "parts":[{"text":"hi"}] }))
  end

  it "reports a null prefix field as absent and notices an existing cache" do
    parsed = cache_request_math.parse(
      %({"systemInstruction":null,"cachedContent":"cachedContents/abc","contents":[]}).to_slice,
    ).not_nil!

    parsed.prefix[0].should be_nil
    parsed.has_cached_content?.should be_true
    parsed.rest.should eq([{"cachedContent", %("cachedContents/abc")}])
  end

  it "treats an explicit null prefix field as absent for caching" do
    # Upstream's rule is about the body, not its serializer: its own requests
    # carry explicit nulls (`"toolConfig": null` in the pinned transcription
    # body), and a cache must not digest or store a field no model saw.
    with_null = %({"contents":[{"role":"user","parts":[{"text":"hi"}]}],"tools":null})
    without = %({"contents":[{"role":"user","parts":[{"text":"hi"}]}]})

    parsed_null = cache_request_math.parse(with_null.to_slice).not_nil!
    parsed_absent = cache_request_math.parse(without.to_slice).not_nil!

    parsed_null.prefix[1].should be_nil
    # Same digests: a null field is worth nothing to a cache.
    cache_request_math.digests("gemini-3.8-flash", parsed_null).should eq(
      cache_request_math.digests("gemini-3.8-flash", parsed_absent),
    )
    # And it is not written into the cache body.
    body = cache_request_math.cache_body("gemini-3.8-flash", parsed_null, 1, "rig-run", 60_u64).not_nil!
    String.new(body).should_not contain("tools")
  end

  it "returns nil for a body whose contents are not an array" do
    # Upstream deserializes `contents` into a list, so an explicit null fails
    # the whole parse rather than reading as "no contents".
    cache_request_math.parse(%({"contents":null}).to_slice).should be_nil
    cache_request_math.parse(%({"contents":{}}).to_slice).should be_nil
  end

  it "returns nil for a body that is not a JSON object" do
    cache_request_math.parse("not json".to_slice).should be_nil
    cache_request_math.parse("[]".to_slice).should be_nil
  end

  it "digests one boundary per content, stably and prefix-sensitively" do
    body = cache_sample_body
    parsed = cache_request_math.parse(body.to_slice).not_nil!
    digests = cache_request_math.digests("gemini-3.8-flash", parsed)

    # d[0] is the model and the prefix; one more per content boundary.
    digests.size.should eq(3)
    digests.first.size.should eq(64)
    digests.each { |digest| digest.should match(/\A[0-9a-f]{64}\z/) }
    digests.uniq.size.should eq(3)

    # Same bytes, same digests.
    again = cache_request_math.digests("gemini-3.8-flash", cache_request_math.parse(body.to_slice).not_nil!)
    again.should eq(digests)

    # A different model, or a different prefix, moves every boundary.
    cache_request_math.digests("gemini-3.9-flash", parsed).first.should_not eq(digests.first)
    other_prefix = cache_request_math.parse(cache_sample_body(system: %({"parts":[{"text":"be loud"}]})).to_slice).not_nil!
    cache_request_math.digests("gemini-3.8-flash", other_prefix).first.should_not eq(digests.first)

    # The display name ends with the first 40 characters of a digest.
    cache_request_math.short_digest(digests.first).should eq(digests.first[0, 40])
    cache_request_math.short_digest("short").should eq("short")
  end

  it "estimates tokens as bytes over four, without thought signatures" do
    # Gemini expands a replayed thought signature into tokens no explicit
    # cache holds, so the estimate scrubs it first.
    plain = %({"role":"model","parts":[{"text":"hi"}]})
    signed = %({"role":"model","parts":[{"text":"hi","thoughtSignature":"#{"s" * 400}"}]})

    cache_request_math.estimate(plain).should eq(plain.bytesize // 4)
    cache_request_math.estimate(signed).should eq(cache_request_math.estimate(plain))
    # Unparseable input falls back to its raw length.
    cache_request_math.estimate("xxxx").should eq(1_u64)
  end

  it "recognizes a user's new turn, but not a tool result or a model turn" do
    cache_request_math.user_text?(%({"role":"user","parts":[{"text":"hi"}]})).should be_true
    cache_request_math.user_text?(%({"role":"user","parts":[{"text":"hi"},{"text":"there"}]})).should be_true
    cache_request_math.user_text?(%({"role":"user","parts":[{"functionResponse":{"name":"t","response":{}}}]})).should be_false
    cache_request_math.user_text?(%({"role":"user","parts":[{"text":"hi"},{"functionResponse":{"name":"t","response":{}}}]})).should be_false
    cache_request_math.user_text?(%({"role":"model","parts":[{"text":"hi"}]})).should be_false
    cache_request_math.user_text?(%({"parts":[{"text":"hi"}]})).should be_false
    cache_request_math.user_text?("not json").should be_false
  end

  it "strips the contents a cache holds and names it instead" do
    parsed = cache_request_math.parse(cache_sample_body.to_slice).not_nil!
    lease = Crig::Providers::Gemini::Caching::Lease.new(
      name: "cachedContents/abc",
      digest: "d0",
      covers: 1,
      tokens: 900_u64,
      expires_at: 1_000_u64,
      model: "gemini-3.8-flash",
    )

    stripped = cache_request_math.stripped(parsed, lease).not_nil!
    body = JSON.parse(String.new(stripped))

    # Only what comes after the cache is sent; the prefix lives in the cache.
    body["cachedContent"].as_s.should eq("cachedContents/abc")
    body["contents"].as_a.map(&.to_json).should eq([%({"role":"model","parts":[{"text":"hi"}]})])
    body["generationConfig"]["temperature"].as_f.should eq(0.2)
    body["systemInstruction"]?.should be_nil
  end

  it "builds the cachedContents body from the request's own bytes" do
    parsed = cache_request_math.parse(cache_sample_body.to_slice).not_nil!
    body = cache_request_math.cache_body("gemini-3.8-flash", parsed, 2, "rig-run", 3600_u64).not_nil!
    text = String.new(body)

    # Upstream's field order: model, displayName, ttl, the prefix fields in
    # their fixed order, then the covered contents.
    text.should eq(
      %({"model":"models/gemini-3.8-flash","displayName":"rig-run","ttl":"3600s",) +
      %("systemInstruction":{"parts":[{"text":"be brief"}]},) +
      %("contents":[{"role":"user","parts":[{"text":"hello"}]},{"role":"model","parts":[{"text":"hi"}]}]}),
    )
  end

  it "leaves contents out of a cache body that covers none" do
    parsed = cache_request_math.parse(cache_sample_body.to_slice).not_nil!
    body = cache_body_json(cache_sample_body)

    body["contents"]?.should be_nil
    body["systemInstruction"]["parts"][0]["text"].as_s.should eq("be brief")
    body["model"].as_s.should eq("models/gemini-3.8-flash")
    body["ttl"].as_s.should eq("3600s")
    parsed.should_not be_nil
  end

  # Both bodies state the bound explicitly: `Array` clamps a `count` past the
  # end in both `[start, count]` and `[start...end]` spellings, so a sub-slice
  # would quietly cache the whole array instead of reporting upstream's
  # `Option`/nil.
  it "refuses to strip or cache more contents than the request has" do
    parsed = cache_request_math.parse(cache_sample_body.to_slice).not_nil!
    lease = Crig::Providers::Gemini::Caching::Lease.new(
      name: "cachedContents/abc",
      digest: "d0",
      covers: 5,
      tokens: 900_u64,
      expires_at: 1_000_u64,
      model: "gemini-3.8-flash",
    )

    cache_request_math.stripped(parsed, lease).should be_nil
    cache_request_math.cache_body("gemini-3.8-flash", parsed, 5, "rig-run", 60_u64).should be_nil
  end

  it "accepts a covers at either boundary" do
    parsed = cache_request_math.parse(cache_sample_body.to_slice).not_nil!

    # None covered is a prefix cache; all of them is a conversation cache.
    empty = cache_request_math.cache_body("gemini-3.8-flash", parsed, 0, "rig-run", 60_u64)
    empty.should_not be_nil
    JSON.parse(String.new(empty.not_nil!))["contents"]?.should be_nil

    full = cache_request_math.cache_body("gemini-3.8-flash", parsed, 2, "rig-run", 60_u64)
    full.should_not be_nil
    JSON.parse(String.new(full.not_nil!))["contents"].as_a.size.should eq(2)

    # A lease covering everything has nothing left to replay.
    lease = Crig::Providers::Gemini::Caching::Lease.new(
      name: "cachedContents/all",
      digest: "d9",
      covers: 2,
      tokens: 1_800_u64,
      expires_at: 1_000_u64,
      model: "gemini-3.8-flash",
    )
    replayed = JSON.parse(String.new(cache_request_math.stripped(parsed, lease).not_nil!))
    replayed["contents"].as_a.should be_empty
  end
end
