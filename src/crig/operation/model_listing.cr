require "../wire/operation"
require "../wire/call"
require "./model_page"
require "./whole"

module Crig
  module Operation
    # Listing provider models, one page per call (upstream
    # `operation::ModelListing`, #2538). The request is the cursor of the page
    # to read (`nil` for the first page), the end is one page, and the fold is
    # the whole answer.
    class ModelListing < Crig::Wire::Operation
      alias Request = String?
      alias Event = Crig::Wire::Infallible
      alias End = ModelPage
      alias Response = ModelPage
      alias Fold = Whole(ModelListing)

      def fold(_request : Request, _call : Crig::Wire::Call) : Fold
        Fold.new
      end
    end
  end
end
