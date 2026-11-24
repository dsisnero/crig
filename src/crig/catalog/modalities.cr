module Crig
  module Catalog
    # What a model reads (upstream `catalog::Modalities`). The catalog records
    # only input modalities; output is text for every model it lists.
    struct Modalities
      getter? text : Bool
      getter? image : Bool
      getter? audio : Bool
      getter? video : Bool
      getter? pdf : Bool

      def initialize(
        @text : Bool = false,
        @image : Bool = false,
        @audio : Bool = false,
        @video : Bool = false,
        @pdf : Bool = false,
      )
      end
    end
  end
end
