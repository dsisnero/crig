module Crig
  # Why a model-emitted tool call was rejected (upstream
  # `rig_agent::run::policy::InvalidToolCallReason`, #2447): the name is not an
  # executable tool for the turn, or a complete call carried non-JSON
  # arguments (whose raw text the context retains).
  struct InvalidToolCallReason
    enum Kind
      UnknownTool
      MalformedArguments
    end

    getter kind : Kind
    # What the JSON parser rejected, for `MalformedArguments`.
    getter error : String?

    def initialize(@kind : Kind, @error : String? = nil)
    end

    def self.unknown_tool : self
      new(Kind::UnknownTool)
    end

    def self.malformed_arguments(error : String) : self
      new(Kind::MalformedArguments, error)
    end
  end
end
