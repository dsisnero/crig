module Crig
  module Routing
    # What a prompt is asking for (Chronicle's `Routing::Intent`). A route
    # states the intent it serves, so a receipt says *why* a model was
    # chosen, not only which one; matching itself stays with the keywords, so
    # a decision never depends on a model call.
    enum Intent
      Chat
      Plan
      Edit
      Review
      Summarize
    end
  end
end
