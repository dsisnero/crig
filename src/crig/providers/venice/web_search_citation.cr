module Crig::Providers::Venice
  struct WebSearchCitation
    getter title : String
    getter url : String
    getter content : String
    getter date : String

    def initialize(@title : String = "", @url : String = "", @content : String = "", @date : String = "")
    end

    def self.from_json_value(value : JSON::Any) : self
      new(value["title"]?.try(&.as_s?) || "", value["url"]?.try(&.as_s?) || "", value["content"]?.try(&.as_s?) || "", value["date"]?.try(&.as_s?) || "")
    end
  end
end
