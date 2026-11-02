require "../model/listing"

module Crig
  module Operation
    # One page of a model listing, and the cursor of the page after it
    # (upstream `operation::ModelPage`, #2538).
    struct ModelPage
      # The page's models, in the order the provider listed them.
      getter models : Crig::ModelList
      # The next page's cursor. `nil` on the last page.
      getter next : String?

      def initialize(@models : Crig::ModelList = Crig::ModelList.new([] of Crig::Model::Model), @next : String? = nil)
      end
    end
  end
end
