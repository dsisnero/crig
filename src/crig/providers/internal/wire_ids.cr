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
