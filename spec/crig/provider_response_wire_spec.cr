require "../spec_helper"

# The stored form of a preserved provider response (upstream
# `provider_response.rs`'s `ProviderResponseErrorWire`): the identity travels —
# status, body, request id, code, transient verdict and refusal — while the
# volatile transport headers and the caller's route do not, so a replay record
# stays stable.
#
# Upstream's wire struct is `#[serde(deny_unknown_fields)]` and its status is an
# `http::StatusCode`, which is why the cells below care about what is **refused**:
# a record written by another format (one that names `headers`) or one carrying a
# status no HTTP response can have is a different schema, not a provider reply.
private alias ProviderResponse = Crig::ProviderResponseError

private def stored_reply : ProviderResponse
  ProviderResponse.new(429, "slow")
    .with_provider_request_id("req-1")
    .with_headers(HTTP::Headers{"retry-after" => "7", "date" => "Thu, 03 Sep 2026 21:39:09 GMT"})
end

describe ProviderResponse do
  # upstream `provider_response_error_round_trips_its_identity_and_not_its_headers`
  it "round-trips its identity and not its headers" do
    error = stored_reply
    json = error.to_json

    json.should_not contain("headers")
    json.should_not contain("route")

    back = ProviderResponse.from_json(json)
    back.should eq(error.with_headers(nil))
    back.headers.should be_nil
    back.status.should eq(429)
    back.body.should eq("slow")
    back.provider_request_id.should eq("req-1")

    bare = ProviderResponse.without_status("gone")
    ProviderResponse.from_json(bare.to_json).should eq(bare)
  end

  it "refuses a record that names a field the wire does not have" do
    # `headers` is the field a record from another format carries; accepting it
    # would read a schema this build does not write.
    expect_raises(JSON::ParseException) do
      ProviderResponse.from_json(%({"status":429,"body":"slow","provider_request_id":null,"headers":[]}))
    end
  end

  it "refuses a status no HTTP response can have" do
    expect_raises(JSON::ParseException) do
      ProviderResponse.from_json(%({"status":99,"body":"","provider_request_id":null}))
    end
  end

  # upstream `an_absent_id_leaves_the_message_unchanged`: a missing or empty id is
  # no id — never a secondary failure — and the message says nothing about one.
  it "treats an empty request id as no id, in the reply and in the message" do
    ProviderResponse.new(400, "bad").with_provider_request_id("").provider_request_id.should be_nil

    error = Crig::ProviderError.from_http_response(400, "bad").with_provider_request_id("")
    error.provider_request_id.should be_nil
    error.message.to_s.should_not contain("request id")
  end

  # upstream `stamping_never_overwrites_an_earlier_id_and_is_a_no_op_without_a_slot`:
  # the site that saw the reply is the authority on its id, and a variant with no
  # slot for one absorbs the call unchanged.
  it "keeps the first captured request id and leaves a slotless failure alone" do
    stamped = Crig::ProviderError.from_http_response(400, "bad")
      .with_provider_request_id("first")
      .with_provider_request_id("second")
    stamped.provider_request_id.should eq("first")

    diagnostic = Crig::ProviderError.provider("rig diagnostic")
    diagnostic.with_provider_request_id("req_abc").should be(diagnostic)
    diagnostic.provider_request_id.should be_nil
  end

  it "omits the fields upstream's wire omits" do
    bare = JSON.parse(ProviderResponse.new(400, "bad").to_json)

    # The three the wire always states, null included.
    bare.as_h.has_key?("status").should be_true
    bare["status"].as_i.should eq(400)
    bare.as_h.has_key?("body").should be_true
    bare["provider_request_id"].raw.should be_nil
    # The three it states only when set.
    bare.as_h.has_key?("code").should be_false
    bare.as_h.has_key?("transient").should be_false
    bare.as_h.has_key?("refusal").should be_false

    flagged = JSON.parse(ProviderResponse.new(400, "bad").with_code("x").with_transient(false).with_refusal(true).to_json)
    flagged["code"].as_s.should eq("x")
    flagged["transient"].as_bool.should be_false
    flagged["refusal"].as_bool.should be_true
  end
end
