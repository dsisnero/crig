require "json"
require "../../completion/message"

module Crig
  module Providers
    module Internal
      # Converted messages carried a different number of tool calls and results
      # than their source.
      class WireSlotCount < Exception
        # The message whose slots disagreed. Named `message_index` because
        # `Exception#message` is the rendered message (documented divergence
        # from upstream's `message` field).
        getter message_index : Int32
        # The slots the source message planned.
        getter expected : Int32
        # The slots the converted message offered.
        getter actual : Int32

        def initialize(message_index : Int32, @expected : Int32, @actual : Int32)
          @message_index = message_index
          super("tool id slot count at message #{message_index}: expected #{@expected}, got #{@actual}")
        end
      end

      # How a request spells its tool calls' ids on a wire that requires one
      # (upstream `providers::internal::wire_ids::WireIds`, #2613, #2617). A
      # provider's id is sent as it is; an id rig issued is spelled as a
      # request-local alias, `tool-<n>` in order of first appearance, that no
      # provider id of the request uses. The spelling is deterministic, so the
      # same history always encodes to the same bytes.
      #
      # A result shares its call's alias: a call and its result carry the same
      # local id, so `tool-<n>` answers the call it belongs to.
      struct WireIds
        @ids : Hash({Int32, Int32}, String)
        @by_call = {} of {Bool, String} => String

        # The spelling of every call and result in `history`.
        def self.new(history : Array(Crig::Completion::Message)) : self
          new(history, [] of String)
        end

        # `new`, with provider handles carried outside tool calls (such as
        # Anthropic server tools) that no alias may take.
        def self.with_reserved(history : Array(Crig::Completion::Message), reserved : Enumerable(String)) : self
          new(history, reserved)
        end

        def initialize(history : Array(Crig::Completion::Message), reserved : Enumerable(String))
          occurrences = [] of {Int32, Int32, String?, String?}
          history.each_with_index do |entry, message|
            entry.content.each_with_index do |part, content|
              case part
              when Crig::Completion::AssistantContent
                next unless part.kind.tool_call?
                call = part.tool_call || next
                provider = call.provider.try(&.call_id)
                occurrences << {message, content, provider, provider.nil? ? call.id : nil}
              when Crig::Completion::UserContent
                next unless part.kind.tool_result?
                result = part.tool_result || next
                provider = result.provider.try(&.call_id)
                occurrences << {message, content, provider, provider.nil? ? result.call : nil}
              end
            end
          end

          used = Set(String).new
          occurrences.each do |occurrence|
            if provider = occurrence[2]
              used << provider
            end
          end
          reserved.each { |value| used << value }

          aliases = Hash(String, String).new
          next_index = 0
          ids = Hash({Int32, Int32}, String).new
          occurrences.each do |(message, content, provider, local)|
            spelled =
              if provider
                provider
              else
                aliases[local.as(String)] ||= begin
                  candidate = ""
                  loop do
                    candidate = "tool-#{next_index}"
                    next_index += 1
                    break if used.add?(candidate)
                  end
                  candidate
                end
              end
            ids[{message, content}] = spelled
          end
          @ids = ids
        end

        # v0.44 identity-keyed planning. The positional planner remains for
        # provider readers registered for retirement in Phase 6.
        def self.for_target(history : Array(Crig::Completion::Message), target : Crig::Completion::History::ReplayTarget, model : String) : self
          calls = [] of {String, Bool}
          used = Set(String).new
          history.each do |message|
            message.content.each do |part|
              case part
              when Crig::Completion::AssistantContent
                if call = part.tool_call
                  calls << {call.id, call.local?}
                elsif opaque = part.opaque
                  if pair = target.hosted_pair(opaque.item)
                    used << pair[1]
                  end
                end
              when Crig::Completion::UserContent
                if result = part.tool_result
                  calls << {result.call, result.local?}
                end
              end
            end
          end
          calls.each { |id, local| used << id unless local }
          by_call = {} of {Bool, String} => String
          next_index = 0
          calls.each do |id, local|
            next if by_call.has_key?({local, id})
            spelled = id
            if local
              loop do
                spelled = target.normalize_tool_call_id("tool-#{next_index}", model, nil)
                next_index += 1
                break if used.add?(spelled)
              end
            end
            by_call[{local, id}] = spelled
          end
          new({} of {Int32, Int32} => String, by_call)
        end

        private def initialize(@ids : Hash({Int32, Int32}, String), @by_call : Hash({Bool, String}, String))
        end

        def of(call : String) : String?
          @by_call[{false, call}]? || @by_call[{true, call}]?
        end

        def of(call : Crig::Completion::ToolCall) : String?
          @by_call[{call.local?, call.id}]?
        end

        def of(result : Crig::Completion::ToolResult) : String?
          @by_call[{result.local?, result.call}]?
        end

        def spell(call : Crig::Completion::ToolCall) : String
          of(call) || call.id
        end

        def spell(result : Crig::Completion::ToolResult) : String
          of(result) || result.call
        end

        def spell(call : String) : String
          of(call) || call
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

        # The spelling for the call or result at this position of the history,
        # `nil` for other content.
        def get(message : Int32, content : Int32) : String?
          @ids[{message, content}]?
        end

        # One message's spellings, in content order.
        def spellings(message : Int32) : Array(String)
          planned = [] of {Int32, String}
          @ids.each do |(entry, content), id|
            planned << {content, id} if entry == message
          end
          planned.sort_by! { |(content, _)| content }
          planned.map { |(_, id)| id }
        end

        # Assign one converted message's id slots, in the source message's
        # tool-content order. Conversion may split or drop text and reasoning
        # but keeps every call and result, so the counts must agree. The slots
        # are left unchanged when they do not.
        def apply(message : Int32, slots : Array(String)) : Nil
          spellings = self.spellings(message)
          if spellings.size != slots.size
            raise WireSlotCount.new(message, spellings.size, slots.size)
          end
          slots.each_index { |index| slots[index] = spellings[index] }
        end
      end
    end
  end
end
