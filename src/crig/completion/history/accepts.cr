module Crig::Completion::History
  struct Accepts
    property? user_images : Bool
    property? assistant_images : Bool
    property? tool_result_images : Bool
    property? tools : Bool

    def initialize(@user_images : Bool = true, @assistant_images : Bool = true, @tool_result_images : Bool = true, @tools : Bool = true)
    end

    ALL  = new
    TEXT = new(false, false, false, true)
  end
end
