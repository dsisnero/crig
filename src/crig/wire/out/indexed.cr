require "../../operation/block"

module Crig::Wire
  # The indexed completion writer API (operation/completion.rs::Out).
  class Out(Op, E, EndT, F)
    def open(index : UInt64, block : Crig::Operation::Block, item : JSON::Any) : Nil
      @shared.fold.open_item(@shared.items, index, block, item)
    end

    def push(index : UInt64, fragment : String) : Nil
      @shared.fold.push_item(@shared.items, index, fragment)
    end

    # The returned JSON replaces the item; mutable edits may return the same value.
    def edit(index : UInt64, &edit : JSON::Any -> JSON::Any) : Nil
      @shared.fold.edit_item(@shared.items, index, &edit)
    end

    def cite(index : UInt64, citation : WireCitation) : Nil
      @shared.fold.cite_item(@shared.items, index, [citation], false)
    end

    def set_citations(index : UInt64, citations : Array(WireCitation)) : Nil
      @shared.fold.cite_item(@shared.items, index, citations, true)
    end

    def close(index : UInt64) : Nil
      @shared.fold.close_item(@shared.items, index, false)
    end

    def finish(index : UInt64) : Nil
      @shared.fold.close_item(@shared.items, index, true)
    end

    def finish_open : Nil
      @shared.fold.finish_items(@shared.items, true)
    end

    def whole(index : UInt64, block : Crig::Operation::Block, item : JSON::Any, text : String) : Nil
      open(index, block, item)
      push(index, text)
      finish(index)
    end

    def order_by_index : Nil
      @shared.fold.order_by_index
    end

    def lead(index : UInt64) : Nil
      @shared.fold.lead(index)
    end

    def restate(index : UInt64, text : String) : Nil
      @shared.fold.restate_item(index, text)
    end

    def fragment(index : UInt64?, fragment : Crig::Operation::CallFragment) : Nil
      @shared.fold.fragment_item(@shared.items, index, fragment)
    end

    def announce(index : UInt64, arguments : JSON::Any) : Nil
      @shared.fold.announce_item(index, arguments)
    end

    # Price the provider's billable counters using the request's origin.
    def catalog_cost(usage : Crig::Completion::Usage) : Crig::Completion::Cost?
      origin = @shared.fold.origin
      Crig::Operation::Priced.usage(usage, origin.provider, origin.model).cost
    end

    def fresh_index : UInt64
      @shared.fold.fresh_index
    end

    def run(block : Crig::Operation::Block, fragment : String) : UInt64
      @shared.fold.run_item(@shared.items, block, fragment)
    end

    def end_run : Nil
      @shared.fold.end_run(@shared.items)
    end
  end
end
