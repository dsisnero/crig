require "deque"

module Crig::Completion::History
  # Renames preserve the provider/local variant and pair each result by value.
  class Renamed
    @to = {} of CallId => Deque(CallId)
    @taken = Set(String).new

    def turn : Nil
      @to.clear
    end

    def claim(source : CallId, wanted : String) : CallId
      id = source
      unless source.local?
        wire = wanted
        attempt = 1_u64
        while @taken.includes?(wire)
          digits = attempt.to_s(36)
          wire = wanted.chars.first(Math.max(wanted.size - digits.size, 0)).join + digits
          attempt += 1
        end
        @taken << wire
        id = CallId.from_wire(wire) unless wire == source.wire
      end
      (@to[source] ||= Deque(CallId).new) << id
      id
    end

    def answer(source : CallId) : CallId?
      ids = @to[source]? || return
      ids.size > 1 ? ids.shift : ids.first?
    end
  end
end
