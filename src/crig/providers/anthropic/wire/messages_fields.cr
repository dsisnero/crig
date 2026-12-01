module Crig::Providers::Anthropic::Wire
  # Lenient field reads shared by Messages decoding and observation.
  module MessagesFields
    def self.value(item : JSON::Any?, key : String) : JSON::Any?
      item.try(&.as_h?).try(&.[key]?)
    end

    def self.str(item : JSON::Any?, key : String) : String?
      value(item, key).try(&.as_s?)
    end

    def self.array(item : JSON::Any?, key : String) : Array(JSON::Any)
      value(item, key).try(&.as_a?) || [] of JSON::Any
    end

    def self.number(item : JSON::Any?, key : String) : UInt64?
      value(item, key).try(&.as_i64?).try { |count| count >= 0 ? count.to_u64 : nil }
    end
  end
end
