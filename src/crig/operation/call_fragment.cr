module Crig
  module Operation
    # One fragment of a buffered tool call (upstream
    # `operation::completion::CallFragment`, #2538).
    #
    # A wire streams a call as it learns it: the id, the output-item id a
    # dual-identifier wire issues beside it, the name, and a piece of the
    # argument JSON may each arrive in a different frame.
    struct CallFragment
      # The provider's id for the call.
      getter id : String?
      # The output-item id a dual-identifier wire issues beside it.
      getter item_id : String?
      # The tool's name.
      getter name : String?
      # A fragment of the argument JSON.
      getter arguments : String?

      def initialize(
        @id : String? = nil,
        @item_id : String? = nil,
        @name : String? = nil,
        @arguments : String? = nil,
      )
      end
    end
  end
end
