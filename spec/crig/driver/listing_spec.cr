require "../../spec_helper"
require "log/spec"
require "../../support/wire_listing"

# Characterization of `operation/listing.rs`'s model listing and the driver's
# cursor paging (upstream #2538, rig#2334): one call reads one page, `list`
# follows every continuation, and a malformed cursor cannot loop forever.
describe "Operation::ModelListing (v0.43)" do
  it "reads one page per call, whatever cursor it names" do
    transport = WireSpecSequencedTransport.new([WireSpecCatalogue.page(["a", "b"], next_cursor: "b")])
    model = Crig::Driver::Model.new(WireSpecCatalogue.new, transport)

    result = model.call(nil)

    result.models.map(&.id).should eq(["a", "b"])
    result.next.should eq("b")
    transport.requests.size.should eq(1)
  end

  it "follows every continuation of a paged listing" do
    transport = WireSpecSequencedTransport.new([
      WireSpecCatalogue.page(["a", "b"], next_cursor: "b"),
      WireSpecCatalogue.page(["c"]),
    ])
    model = Crig::Driver::Model.new(WireSpecCatalogue.new, transport)

    models = model.list

    models.map(&.id).should eq(["a", "b", "c"])
    transport.requests.map(&.resource).should eq([
      "https://echo.invalid/v1/models",
      "https://echo.invalid/v1/models?after=b",
    ])
  end

  it "stops after the page that repeats the cursor which fetched it" do
    # The second page names the cursor that fetched it, so the next request
    # would be identical to the one just answered (rig#2334).
    transport = WireSpecSequencedTransport.new([
      WireSpecCatalogue.page(["a"], next_cursor: "b"),
      WireSpecCatalogue.page(["b"], next_cursor: "b"),
      WireSpecCatalogue.page(["never"]),
    ])
    model = Crig::Driver::Model.new(WireSpecCatalogue.new, transport)

    models = model.list

    models.map(&.id).should eq(["a", "b"])
    transport.requests.size.should eq(2)
  end

  it "stops at the page ceiling when the cursor keeps changing" do
    replies = Array.new(Crig::Driver::MAX_CONTINUATION_PAGES + 5) do |index|
      WireSpecCatalogue.page(["m#{index}"], next_cursor: "c#{index + 1}")
    end
    transport = WireSpecSequencedTransport.new(replies)
    model = Crig::Driver::Model.new(WireSpecCatalogue.new, transport)

    models = model.list

    models.len.should eq(Crig::Driver::MAX_CONTINUATION_PAGES)
    transport.requests.size.should eq(Crig::Driver::MAX_CONTINUATION_PAGES)
  end

  it "warns when a cursor guard stops the listing" do
    Log.capture do |logs|
      transport = WireSpecSequencedTransport.new([
        WireSpecCatalogue.page(["a"], next_cursor: "b"),
        WireSpecCatalogue.page(["b"], next_cursor: "b"),
      ])
      Crig::Driver::Model.new(WireSpecCatalogue.new, transport).list.len.should eq(2)
      logs.check(:warn, /repeated its pagination cursor/)
    end

    Log.capture do |logs|
      replies = Array.new(Crig::Driver::MAX_CONTINUATION_PAGES + 5) do |index|
        WireSpecCatalogue.page(["m#{index}"], next_cursor: "c#{index + 1}")
      end
      Crig::Driver::Model.new(WireSpecCatalogue.new, WireSpecSequencedTransport.new(replies)).list
      logs.check(:warn, /hit its #{Crig::Driver::MAX_CONTINUATION_PAGES}-page ceiling/)
    end
  end

  # Ported from `tests/model_listing_warnings.rs`'s
  # `a_completed_multi_page_listing_reports_no_page_ceiling` (rig#2339): the
  # guards warn only when a page is *refused*. A listing the provider ends is not
  # a ceiling, however many pages it took; deciding that from the leftover cursor
  # fired the warning on every real multi-page listing.
  it "reports no guard warning for a listing the provider ends" do
    Log.capture(level: Log::Severity::Warn) do |logs|
      transport = WireSpecSequencedTransport.new([
        WireSpecCatalogue.page(["a"], next_cursor: "a"),
        WireSpecCatalogue.page(["b"], next_cursor: "b"),
        WireSpecCatalogue.page(["c"]),
      ])
      Crig::Driver::Model.new(WireSpecCatalogue.new, transport).list.map(&.id)
        .should eq(["a", "b", "c"])

      # `empty` is the absence assertion: a completed listing logs no warning.
      logs.empty
    end
  end

  it "names the provider and the request path when a page is rejected" do
    model = Crig::Driver::Model.new(
      WireSpecCatalogue.new,
      WireSpecFailingTransport.new(
        Crig::ProviderError.from_http_response(404, "Not found"),
      ),
    )

    error = expect_raises(Crig::ProviderError) { model.list }

    error.preserved_reply?.should be_true
    error.provider_response_status.should eq(404)
    # The concrete path of the request that failed, not the wire's template.
    error.message.to_s.should contain("[provider=echo path=/v1/models]")
  end
end
