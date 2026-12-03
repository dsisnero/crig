module Crig::Providers::Anthropic
  enum CacheTtl
    FiveMinutes
    OneHour

    def to_wire : String
      case self
      in .five_minutes? then "5m"
      in .one_hour?     then "1h"
      end
    end

    # The lifetime a stored name states, or nil for one this build does not
    # know.
    def self.from_wire?(name : String) : self?
      case name
      when "5m" then FiveMinutes
      when "1h" then OneHour
      end
    end
  end
end
