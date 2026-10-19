require "./arguments"

module Crig
  module Operation
    # One tool call a provider streams under a wire index, until its id and
    # name are both known and it opens (upstream
    # `operation::completion::Pending`, #2538).
    #
    # A wire may send the name before the id, or the id after most of the
    # argument text. The buffered call keeps what has arrived until the writer
    # can open a real call for it.
    class Pending
      # The provider's id for the call, once a fragment named one.
      property id : String?
      # The output-item id a dual-identifier wire issues beside it.
      property item_id : String?
      # The tool's name so far; empty until the wire names one.
      property name : String
      # The argument text that arrived before the call opened.
      property arguments : Arguments
      # A signature and metadata the wire attached before the call opened.
      property signature : String?
      property additional_params : JSON::Any?
      # The call's draft slot, once it opened.
      property open : Int32?

      def initialize
        @id = nil
        @item_id = nil
        @name = ""
        @arguments = Arguments.new
        @signature = nil
        @additional_params = nil
        @open = nil
      end
    end
  end
end
