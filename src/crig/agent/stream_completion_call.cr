module Crig
  # The accounting record of one completed model attempt, delivered when it
  # finishes rather than deferred until the whole agent run ends.
  struct StreamCompletionCall
    getter call : CompletionCall

    def initialize(@call : CompletionCall)
    end
  end
end
