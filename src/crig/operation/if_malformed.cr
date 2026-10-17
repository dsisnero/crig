module Crig
  module Operation
    # What to do with a call whose arguments do not parse when it closes
    # (upstream `operation::IfMalformed`, #2538).
    enum IfMalformed
      # Fail the reply: the provider said the call was complete.
      Fail
      # Deliver the call with `{}` arguments: the provider superseded it
      # mid-assembly.
      EmptyObject
      # Drop it: its input never fully arrived.
      Drop
      # Leave it open: the close was a probe, and more input may follow.
      KeepOpen
    end
  end
end
