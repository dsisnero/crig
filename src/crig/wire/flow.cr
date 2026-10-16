module Crig
  module Wire
    # Whether a decoder step left the reply open (upstream #2538). Only an
    # `Ended` reply is closed; nothing is read after it.
    #
    # Upstream's `Ended` proof is a Rust ownership device with no Crystal
    # equivalent (the GC owns the erased handles), so `Flow` is a plain enum
    # whose generated `more?`/`ended?` predicates carry the same contract.
    enum Flow
      # The reply continues.
      More
      # The provider ended the reply; nothing is read after it.
      Ended
    end
  end
end
