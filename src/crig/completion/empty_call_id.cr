module Crig::Completion
  class EmptyCallId < MessageError
    def initialize
      super("a provider call id cannot be empty")
    end
  end
end
