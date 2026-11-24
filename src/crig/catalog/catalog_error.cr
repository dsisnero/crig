module Crig
  module Catalog
    # Why catalog data did not load (upstream `catalog::CatalogError`): the text
    # is not a models.dev-style catalog — an object of provider keys, each with a
    # `models` object keyed by model id. Upstream's one variant carries the
    # `serde_json` error; this carries its message, because Crystal has no
    # payload-carrying enum.
    class CatalogError < Exception
      def self.malformed(reason : String) : self
        new("not a models.dev-style catalog: #{reason}")
      end
    end
  end
end
