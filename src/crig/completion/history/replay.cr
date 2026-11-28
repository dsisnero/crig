module Crig::Completion::History
  struct Replay
    enum Kind
      Item
      Identity
      Rebuild
    end

    getter kind : Kind
    getter item : JSON::Any?
    getter identity : Hash(String, JSON::Any)

    def initialize(@kind : Kind, @item : JSON::Any? = nil, @identity = {} of String => JSON::Any)
    end
  end
end
