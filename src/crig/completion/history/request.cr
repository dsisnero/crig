module Crig::Completion::History
  # The request-specific inputs adapt reads; direct adapt defaults to tools.
  struct Request
    getter model : String?
    getter? stored : Bool
    getter? tools : Bool
    getter context : Crig::Completion::Fingerprint?

    def initialize(@model : String? = nil, @stored : Bool = false, @tools : Bool = true, @context : Crig::Completion::Fingerprint? = nil)
    end
  end
end
