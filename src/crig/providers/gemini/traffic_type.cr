require "base64"

module Crig::Providers::Gemini
  enum TrafficType
    TRAFFIC_TYPE_UNSPECIFIED
    ON_DEMAND
    PROVISIONED_THROUGHPUT
  end
end
