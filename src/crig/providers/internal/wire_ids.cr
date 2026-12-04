require "json"
require "../../completion/message"

module Crig::Providers::Internal
  # Identity-keyed wire spellings; no positional converter slots remain.
  struct WireIds
    alias C = Crig::Completion
    @by_call : Hash(C::CallId, String)

    private def initialize(@by_call : Hash(C::CallId, String))
    end

    def self.for_target(history : Array(C::Message), target : C::History::ReplayTarget, model : String) : self
      ids = [] of C::CallId
      used = Set(String).new
      history.each do |message|
        message.content.each do |part|
          case part
          when C::AssistantContent
            if call = part.tool_call
              ids << call.id
            elsif opaque = part.opaque
              target.hosted_pair(opaque.item).try { |pair| used << pair[1] }
            end
          when C::UserContent
            part.tool_result.try { |result| ids << result.call }
          end
        end
      end
      ids.each { |id| id.provider.try { |provider| used << provider.as_str } }
      by_call = {} of C::CallId => String
      next_index = 0
      ids.each do |id|
        next if by_call.has_key?(id)
        spelled = id.wire
        if id.local?
          loop do
            spelled = target.normalize_tool_call_id("tool-#{next_index}", model, nil)
            next_index += 1
            break if used.add?(spelled)
          end
        end
        by_call[id] = spelled
      end
      new(by_call)
    end

    def of(call : C::CallId) : String?
      @by_call[call]?
    end

    def spell(call : C::CallId) : String
      of(call) || call.wire
    end

    # The alphabet the upstream Chat normalizer uses before combining ids.
    def self.legal_call_id(id : String, max : Int32) : String
      id.chars.first(max).map { |char| char.ascii_alphanumeric? || char == '_' || char == '-' ? char : '_' }.join
    end

    # pi's two multiplicative UInt32 hashes over UTF-16 code units.
    def self.short_hash(text : String) : String
      first = 0xdead_beef_u32
      second = 0x41c6_ce57_u32
      bytes = text.encode("UTF-16LE")
      bytes.each_slice(2) do |pair|
        unit = pair[0].to_u32 | (pair[1].to_u32 << 8)
        first = (first ^ unit) &* 2_654_435_761_u32
        second = (second ^ unit) &* 1_597_334_677_u32
      end
      first = ((first ^ (first >> 16)) &* 2_246_822_507_u32) ^ ((second ^ (second >> 13)) &* 3_266_489_909_u32)
      second = ((second ^ (second >> 16)) &* 2_246_822_507_u32) ^ ((first ^ (first >> 13)) &* 3_266_489_909_u32)
      second.to_s(36) + first.to_s(36)
    end
  end
end
