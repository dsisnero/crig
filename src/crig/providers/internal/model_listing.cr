require "log"

module Crig
  module Providers
    module Internal
      module ModelListing
        MAX_LISTING_PAGES = 1000

        # Drives a cursor-based provider listing without allowing a malformed
        # gateway response to repeat a request indefinitely.  A missing or
        # unchanged cursor returns the pages already collected; the latter is
        # observable upstream as a warning, for which Crystal has no tracing
        # equivalent in this transport layer.
        def self.paginate_models(&fetch_page : String? -> Tuple(Array(Crig::Model::Model), String?)) : Crig::ModelList
          models = [] of Crig::Model::Model
          cursor : String? = nil
          exhausted_page_budget = true

          MAX_LISTING_PAGES.times do
            page_models, next_cursor = fetch_page.call(cursor)
            models.concat(page_models)
            unless next_cursor
              exhausted_page_budget = false
              break
            end
            if cursor == next_cursor
              Log.warn { "model listing repeated its pagination cursor; returning the pages fetched so far" }
              exhausted_page_budget = false
              break
            end

            cursor = next_cursor
          end

          if exhausted_page_budget
            Log.warn { "model listing hit its 1000-page ceiling with a cursor still advancing; returning the pages fetched so far" }
          end

          Crig::ModelList.new(models)
        end

        def self.query_pair(name : String, value : String) : String
          URI::Params.encode({name => value})
        end
      end
    end
  end
end
