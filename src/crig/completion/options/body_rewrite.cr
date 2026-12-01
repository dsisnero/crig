module Crig::Completion::Options
  # Wire-owned normalization around the standard option merge.
  abstract class BodyRewrite
    abstract def raw(fields : Hash(String, JSON::Any)) : Nil
    abstract def apply(body : Hash(String, JSON::Any)) : Nil
  end
end
