module Crig
  module Wire
    # Reply mode used by a wire to select request encoding and framing
    # (upstream #2538).
    enum Mode
      # One whole reply.
      Unary
      # A streamed reply.
      Streaming
    end
  end
end
