module Crig::Providers::Gemini::Interactions
  # Transport mode overrides even the raw stream parameter, after the merge.
  class StreamRewrite < Crig::Completion::Options::BodyRewrite
    def initialize(@stream : Bool)
    end

    def raw(fields : Hash(String, JSON::Any)) : Nil
    end

    def apply(body : Hash(String, JSON::Any)) : Nil
      body["stream"] = JSON::Any.new(@stream)
    end
  end
end
