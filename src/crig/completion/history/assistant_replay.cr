module Crig::Completion
  struct AssistantContent
    # Provider items leave through this door; adapting the history first decides
    # which blocks are eligible. Never mutate the stored item's id in place.
    def replay(target : History::ReplayTarget, ids : Crig::Providers::Internal::WireIds) : History::Replay
      if item = native_item
        if @kind.tool_call? && (slot = target.call_id_slot) && (call = @tool_call)
          copied = JSON.parse(item.to_json)
          if id = ids.of(call.id)
            copied = History.set_pointer(copied, slot, JSON::Any.new(id))
          end
          return History::Replay.new(History::Replay::Kind::Item, copied)
        end
        return History::Replay.new(History::Replay::Kind::Item, item)
      end
      identity = stale_item.try { |stale| target.identity(stale) } || {} of String => JSON::Any
      History::Replay.new(identity.empty? ? History::Replay::Kind::Rebuild : History::Replay::Kind::Identity, identity: identity)
    end
  end
end
