module Crig
  module Streaming
    # The assistant content a stream's `items` delivered, as its partial reply
    # holds it: every part that ended, in start order, and the text of a text
    # or reasoning part still open. The items hold no provider end, so no
    # block keeps its provider item and the content replays canonically
    # (upstream `streaming::delivered`).
    def self.delivered(items : Array(Item(StreamEvent))) : Array(Completion::AssistantContent)
      turn = Operation::Turn.relayed("delivered")
      items.each do |item|
        event = item.event
        next unless event

        begin
          turn.absorb(event)
        rescue
          break
        end
      end
      reply = Wire::Reply.new(provider: "")
      turn.partial(nil, reply).choice
    end
  end
end
