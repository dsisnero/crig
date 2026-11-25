module Crig::Providers::Venice
  struct Cost
    getter usd : Float64
    getter diem : Float64

    def initialize(@usd : Float64 = 0.0, @diem : Float64 = 0.0)
    end

    def self.from_json_value(value : JSON::Any) : self
      new(number(value["usd"]?), number(value["diem"]?))
    end

    # A counter Venice may state whole (`"diem": 0`) or fractional; upstream
    # reads either as an `f64`.
    private def self.number(value : JSON::Any?) : Float64
      return 0.0 unless value
      return value.as_f if value.raw.is_a?(Float64)
      return value.as_i.to_f if value.raw.is_a?(Int64)

      0.0
    end
  end
end
