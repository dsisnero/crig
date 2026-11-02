require "log"

module Crig
  module Driver
    # Page count after which a listing's cursors are ignored, preventing
    # infinite cursor cycles (upstream `driver::MAX_CONTINUATION_PAGES`).
    MAX_CONTINUATION_PAGES = 1000

    # Read pages until one names no cursor, names the cursor it was asked
    # with, or `MAX_CONTINUATION_PAGES` were read (upstream
    # `driver::follow_cursors`). The block reads the page at a cursor (`nil`
    # for the first) and returns it with the next cursor.
    #
    # A repeated or cycling cursor is a malformed gateway reply, not normal
    # exhaustion, so it is warned about; the pages already read are kept.
    def self.follow_cursors(
      provider : String,
      operation : String,
      &page : String? -> Tuple(P, String?)
    ) : Array(P) forall P
      pages = [] of P
      cursor = nil
      loop do
        read, next_cursor = page.call(cursor)
        pages << read
        break if next_cursor.nil?
        if cursor == next_cursor
          # The next request would be identical to the one just answered, so
          # the page would repeat forever.
          Log.warn do
            "#{provider} #{operation} listing repeated its pagination cursor after " \
            "#{pages.size} pages; returning the pages fetched so far"
          end
          break
        end
        if pages.size >= MAX_CONTINUATION_PAGES
          Log.warn do
            "#{provider} #{operation} listing hit its #{MAX_CONTINUATION_PAGES}-page ceiling " \
            "with a cursor still advancing; returning the pages fetched so far"
          end
          break
        end
        cursor = next_cursor
      end
      pages
    end
  end
end
