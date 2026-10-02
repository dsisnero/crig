module Crig::Providers::Venice
  struct Cost
    getter usd : Float64
    getter diem : Float64

    def initialize(@usd : Float64 = 0.0, @diem : Float64 = 0.0)
    end

    def self.from_json_value(value : JSON::Any) : self
      new(value["usd"]?.try(&.as_f?) || 0.0, value["diem"]?.try(&.as_f?) || 0.0)
    end
  end
end
