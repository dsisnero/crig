require "../../../spec_helper"

# `StripXmlProcessor` markup stripping with XML reference handling (upstream
# #2561, `loaders/epub/loader/tests.rs`).
module Crig::Loaders::Epub
  private def self.stripped(xml : String) : String
    StripXmlProcessor.process(xml)
  end

  describe StripXmlProcessor do
    it "preserves entity text" do
      stripped("<p>A&amp;B&#x21;</p>").should eq("A&B!")
    end

    it "resolves predefined and adjacent references once" do
      {
        "<p>&lt;&gt;&amp;&apos;&quot;</p>" => "<>&'\"",
        "<p>&amp;&#38;&#x26;</p>"          => "&&&",
        "<p>&amp;lt;&amp;#33;</p>"         => "&lt;&#33;",
        "&amp;&#33;"                       => "&!",
      }.each do |xml, expected|
        stripped(xml).should eq(expected)
      end
    end

    it "resolves decimal and hex unicode references" do
      {
        "<p>&#33;&#233;&#128512;</p>"  => "!é😀",
        "<p>&#x21;&#xE9;&#x1F600;</p>" => "!é😀",
        "<p>é&#128512;終</p>"           => "é😀終",
      }.each do |xml, expected|
        stripped(xml).should eq(expected)
      end
    end

    it "preserves whitespace around references" do
      {
        "<p> &amp; </p>"         => " & ",
        "<p>&amp; \t\n &lt;</p>" => "& \t\n <",
        "<p>A &amp; B&#33; </p>" => "A & B! ",
        "<p>&#32;A&#x20;</p>"    => " A ",
        "<p>A&#9;&#xA;B</p>"     => "A\t\nB",
        "<p> \t\n </p>"          => "",
        "<p> &#32;&#x9; </p>"    => "",
      }.each do |xml, expected|
        stripped(xml).should eq(expected)
      end
    end

    it "preserves CDATA literals and boundaries" do
      {
        "<p><![CDATA[&amp;&#33;&unknown;]]></p>" => "&amp;&#33;&unknown;",
        "<p>A<![CDATA[B]]>C</p>"                 => "A B C",
        "<p>A&amp;<![CDATA[B]]>&lt;C</p>"        => "A& B <C",
        "<p><![CDATA[A]]><![CDATA[B]]></p>"      => "A B",
        "<p>A<![CDATA[ ]]>&amp;B</p>"            => "A &B",
        "<p><![CDATA[A]]> &amp; </p>"            => "A  & ",
      }.each do |xml, expected|
        stripped(xml).should eq(expected)
      end
    end

    it "preserves markup boundaries" do
      {
        "<p>A<b>B</b>C</p><p>D</p>"      => "ABCD",
        "<p>A&amp;<b>B&#33;</b>C</p>"    => "A&B!C",
        "<p>A<br/>&amp;B</p>"            => "A&B",
        "<p>A<!-- comment -->&amp;B</p>" => "A&B",
        "<p>A<?note value?>&amp;B</p>"   => "A&B",
        "<p>A<b> </b>&amp;B</p>"         => "A&B",
      }.each do |xml, expected|
        stripped(xml).should eq(expected)
      end
    end

    it "rejects unknown references" do
      ["unknown", "nbsp", "AMP", ""].each do |name|
        expect_raises(XmlProcessingError) do
          stripped("<p>A&#{name};B</p>")
        end
      end
    end

    it "rejects invalid character references" do
      [
        "&#;", "&#x;", "&#xyz;", "&#12z;", "&#+33;", "&#-1;", "&#0;", "&#x0;",
        "&#55296;", "&#xD800;", "&#1114112;", "&#x110000;",
        "&#99999999999999999999;",
      ].each do |reference|
        expect_raises(XmlProcessingError) do
          stripped("<p>A#{reference}B</p>")
        end
      end
    end

    it "rejects unterminated references" do
      ["<p>A&amp</p>", "A&#33", "A&"].each do |xml|
        expect_raises(XmlProcessingError) do
          stripped(xml)
        end
      end
    end
  end
end
