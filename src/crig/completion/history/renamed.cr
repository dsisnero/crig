require "deque"

module Crig::Completion::History
  # One rename queue per source identity, and one reserved set for the history.
  class Renamed
    @to = {} of {Bool, String} => Deque(String)
    @taken = Set(String).new
    @issued = Set(String).new

    def turn : Nil
      @to.clear
    end

    def claim(call : Crig::Completion::ToolCall, wanted : String) : String
      id = call.id
      unless call.local?
        id = wanted
        attempt = 1_u64
        while @taken.includes?(id)
          digits = attempt.to_s(36)
          id = wanted.chars.first(Math.max(wanted.size - digits.size, 0)).join + digits
          attempt += 1
        end
        @taken << id
        if id.empty?
          id = Crig.generate_id
          @issued << id
        end
      end
      (@to[{call.local?, call.id}] ||= Deque(String).new) << id
      id
    end

    # CallId::from_wire issues a local identity for an empty normalized id.
    def issued?(id : String) : Bool
      @issued.includes?(id)
    end

    def answer(result : Crig::Completion::ToolResult) : String?
      ids = @to[{result.local?, result.call}]? || return
      ids.size > 1 ? ids.shift : ids.first?
    end
  end
end
